/// Everything the Reports screen shows, worked out from the ledger.
///
/// [buildReport] is a pure function so that it can run away from the UI thread.
library;

import '../../core/database/database.dart';
import '../../core/services/accrual.dart';

enum DateRangeType {
  today,
  thisWeek,
  thisMonth,
  last30Days,
  last3Months,
  last6Months,
  thisYear,
  allTime,
  custom,
}

class ReportInput {
  final List<Customer> customers;
  final List<Transaction> transactions;
  final List<RecurringTransaction> schedules;
  final List<Payment> payments;
  final DateRangeType range;
  final DateTime? customStart, customEnd;
  final DateTime now;

  const ReportInput({
    required this.customers,
    required this.transactions,
    required this.schedules,
    this.payments = const [],
    required this.range,
    required this.now,
    this.customStart,
    this.customEnd,
  });
}

enum StepKind { day, week, month, year }

/// One step of the period, such as a day or a month.
class ReportStep {
  final DateTime start, end;
  final StepKind kind;
  final double gave, got;

  /// What was owed to the user when the step ended.
  final double balance;

  const ReportStep(
    this.start,
    this.end,
    this.kind,
    this.gave,
    this.got,
    this.balance,
  );
}

class MonthIncome {
  final double received, pending, paid;

  /// Whether any of the month falls inside the chosen period.
  final bool inPeriod;

  const MonthIncome(this.received, this.pending, this.paid, this.inPeriod);
}

/// One loan or recurring payment.
class ChargeItem {
  /// The rate of a loan, or null for a recurring payment.
  final double? rate;
  final String? ratePeriod;
  final double principal;

  /// The note of a recurring payment.
  final String note;

  /// Charged inside the chosen period, and how much of that is not paid.
  final double value, pending;

  /// What a running one brings in a month; 0 once stopped.
  final double monthly;
  final bool running;
  final DateTime? stoppedAt, nextDate;
  final double nextAmount, built;

  const ChargeItem({
    this.rate,
    this.ratePeriod,
    this.principal = 0,
    this.note = '',
    required this.value,
    required this.pending,
    required this.monthly,
    required this.running,
    this.stoppedAt,
    this.nextDate,
    this.nextAmount = 0,
    this.built = 0,
  });
}

/// A customer's loans and recurring payments on one side.
class ChargeGroup {
  final String customerId, name;
  final double value;
  final List<ChargeItem> items;

  const ChargeGroup(this.customerId, this.name, this.value, this.items);

  List<ChargeItem> get running => items.where((i) => i.running).toList();
  double get monthly => running.fold(0, (sum, i) => sum + i.monthly);
}

class Share {
  final String customerId, name;
  final double amount;

  const Share(this.customerId, this.name, this.amount);
}

class FollowUp {
  final String customerId, name;
  final double amount;
  final int days;

  /// False when nothing has ever been received from them.
  final bool everPaid;

  const FollowUp(
    this.customerId,
    this.name,
    this.amount,
    this.days,
    this.everPaid,
  );
}

class Report {
  final double earned, paid, due;
  final int year;
  final List<MonthIncome> months;
  final List<ChargeGroup> earnFrom, payTo;

  /// Balance before the first step.
  final double startBalance;

  /// Net of every included customer today: positive is money to be received.
  final double balance;
  final List<ReportStep> steps;

  /// Money lent or sold that has come back, over all time.
  final double lent, returned;
  final List<Share> get, give;

  /// Owed to the user by age: under 1 month, 1–3, 3–6 and over 6 months.
  final List<double> ages;
  final List<FollowUp> followUps;

  const Report({
    required this.earned,
    required this.paid,
    required this.due,
    required this.year,
    required this.months,
    required this.earnFrom,
    required this.payTo,
    required this.startBalance,
    required this.balance,
    required this.steps,
    required this.lent,
    required this.returned,
    required this.get,
    required this.give,
    required this.ages,
    required this.followUps,
  });
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Whole calendar days from [a] to [b], unaffected by clock changes.
int _daysBetween(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// The first and last day of the chosen period. [earliest] is the date of the
/// oldest entry, where "all time" starts.
(DateTime, DateTime) reportRange(ReportInput input, DateTime? earliest) {
  final today = _day(input.now);
  DateTime back(int days) =>
      DateTime(today.year, today.month, today.day - days);
  return switch (input.range) {
    DateRangeType.today => (today, today),
    DateRangeType.thisWeek => (back(today.weekday - 1), today),
    DateRangeType.thisMonth => (DateTime(today.year, today.month), today),
    DateRangeType.last30Days => (back(29), today),
    DateRangeType.last3Months => (DateTime(today.year, today.month - 2), today),
    DateRangeType.last6Months => (DateTime(today.year, today.month - 5), today),
    DateRangeType.thisYear => (DateTime(today.year), today),
    DateRangeType.allTime => (
      earliest == null || earliest.isAfter(today) ? today : _day(earliest),
      today,
    ),
    DateRangeType.custom => (
      _day(input.customStart ?? DateTime(today.year, today.month)),
      _day(input.customEnd ?? today),
    ),
  };
}

List<(DateTime, DateTime, StepKind)> _steps(
  DateRangeType range,
  DateTime first,
  DateTime last,
) {
  final days = _daysBetween(first, last) + 1;
  final kind = switch (range) {
    DateRangeType.today || DateRangeType.thisWeek => StepKind.day,
    DateRangeType.thisMonth || DateRangeType.last30Days => StepKind.week,
    DateRangeType.last3Months ||
    DateRangeType.last6Months ||
    DateRangeType.thisYear => StepKind.month,
    DateRangeType.allTime =>
      first.year < last.year ? StepKind.year : StepKind.month,
    DateRangeType.custom =>
      days <= 14
          ? StepKind.day
          : days <= 70
          ? StepKind.week
          : days <= 366
          ? StepKind.month
          : StepKind.year,
  };
  final steps = <(DateTime, DateTime, StepKind)>[];
  var from = first;
  while (!from.isAfter(last)) {
    final next = switch (kind) {
      StepKind.day => DateTime(from.year, from.month, from.day + 1),
      StepKind.week => DateTime(from.year, from.month, from.day + 7),
      StepKind.month => DateTime(from.year, from.month + 1),
      StepKind.year => DateTime(from.year + 1),
    };
    var to = DateTime(next.year, next.month, next.day - 1);
    if (to.isAfter(last)) to = last;
    steps.add((from, to, kind));
    from = next;
  }
  return steps;
}

double _signed(Transaction t) => t.type == 'GAVE' ? t.amount : -t.amount;

double _monthly(double amount, String? period) => switch (period) {
  'DAILY' => amount * 30,
  'YEARLY' => amount / 12,
  _ => amount,
};

Report buildReport(ReportInput input) {
  final today = _day(input.now);
  final names = {
    for (final c in input.customers)
      if (!c.isExcluded) c.id: c.name,
  };
  final entries = [
    for (final t in input.transactions)
      if (!t.isExcluded && names.containsKey(t.customerId)) t,
  ]..sort((a, b) => a.date.compareTo(b.date));
  final byId = {for (final t in entries) t.id: t};
  final scheduleByParent = {
    for (final s in input.schedules)
      if (s.linkedTransactionId != null) s.linkedTransactionId!: s,
  };

  // An interest or recurring entry, as opposed to money that changed hands.
  bool isCharge(Transaction t) =>
      (t.isInterestEntry ?? false) ||
      (t.parentTransactionId != null &&
          (scheduleByParent.containsKey(t.parentTransactionId) ||
              (byId[t.parentTransactionId]?.isRecurringParent ?? false)));

  // Entries dated ahead of today count as today, so that the last point of the
  // line matches the balance shown elsewhere.
  DateTime dayOf(Transaction t) => t.date.isAfter(today) ? today : _day(t.date);

  final (first, last) = reportRange(
    input,
    entries.isEmpty ? null : entries.first.date,
  );
  bool inPeriod(Transaction t) {
    final d = _day(t.date);
    return !d.isBefore(first) && !d.isAfter(last);
  }

  // Balances and the steps of the period.
  final open = entries.where((t) => t.due > 0).toList();
  final spans = _steps(input.range, first, last);
  final gave = List<double>.filled(spans.length, 0);
  final got = List<double>.filled(spans.length, 0);
  var startBalance = 0.0;
  var balance = 0.0;
  final balances = <String, double>{};
  var step = 0;
  final sorted = [...open]..sort((a, b) => dayOf(a).compareTo(dayOf(b)));
  for (final t in sorted) {
    balance += _signed(t);
    balances[t.customerId] = (balances[t.customerId] ?? 0) + _signed(t);
    final d = dayOf(t);
    if (d.isBefore(first)) {
      startBalance += _signed(t);
      continue;
    }
    while (step < spans.length && d.isAfter(spans[step].$2)) {
      step++;
    }
    if (step >= spans.length) continue;
    if (t.type == 'GAVE') {
      gave[step] += t.due;
    } else {
      got[step] += t.due;
    }
  }
  var running = startBalance;
  final steps = <ReportStep>[];
  for (final (i, span) in spans.indexed) {
    running += gave[i] - got[i];
    steps.add(ReportStep(span.$1, span.$2, span.$3, gave[i], got[i], running));
  }

  // Money that came back.
  var lent = 0.0;
  var returned = 0.0;
  for (final t in entries) {
    if (isCharge(t) || t.isRecurringParent) continue;
    if (t.type == 'GAVE') {
      lent += t.amount;
      returned += t.settled;
    } else {
      returned += t.due;
    }
  }

  // Interest and recurring charges.
  final charges = entries.where(isCharge).toList();
  final year = last.year;
  final received = List<double>.filled(12, 0);
  final pending = List<double>.filled(12, 0);
  final paidOut = List<double>.filled(12, 0);
  var earned = 0.0;
  var paid = 0.0;
  var due = 0.0;
  for (final t in charges) {
    final earning = t.type == 'GAVE';
    if (t.date.year == year) {
      final m = t.date.month - 1;
      if (!earning) {
        paidOut[m] += t.amount;
      } else {
        received[m] += t.settled;
        pending[m] += t.due;
      }
    }
    if (!inPeriod(t)) continue;
    if (earning) {
      earned += t.amount;
      due += t.due;
    } else {
      paid += t.amount;
    }
  }
  final months = [
    for (var m = 0; m < 12; m++)
      MonthIncome(
        received[m],
        pending[m],
        paidOut[m],
        !DateTime(year, m + 2, 0).isBefore(first) &&
            !DateTime(year, m + 1).isAfter(last),
      ),
  ];

  // Each loan and recurring payment, grouped by customer and side.
  final children = <String, List<Transaction>>{};
  for (final t in charges) {
    final parent = t.parentTransactionId;
    if (parent != null) (children[parent] ??= []).add(t);
  }
  final parents = <String>{
    ...children.keys,
    ...scheduleByParent.keys.where(byId.containsKey),
    for (final t in entries)
      if ((t.interestRate ?? 0) > 0) t.id,
  };
  final sides = <(String, String), List<ChargeItem>>{};
  for (final id in parents) {
    final parent = byId[id];
    final records = children[id] ?? const <Transaction>[];
    final schedule = scheduleByParent[id];
    final customerId =
        parent?.customerId ??
        schedule?.customerId ??
        (records.isEmpty ? null : records.first.customerId);
    if (customerId == null || !names.containsKey(customerId)) continue;

    var value = 0.0;
    var unpaid = 0.0;
    for (final t in records.where(inPeriod)) {
      value += t.amount;
      unpaid += t.due;
    }

    final String type;
    final ChargeItem item;
    if (schedule != null) {
      type = schedule.type;
      final isRunning = schedule.isActive;
      final accrual = recurringAccrual(schedule, now: input.now);
      final from = schedule.lastGeneratedDate;
      item = ChargeItem(
        note: schedule.note,
        value: value,
        pending: unpaid,
        monthly: isRunning ? _monthly(schedule.amount, schedule.frequency) : 0,
        running: isRunning,
        stoppedAt: schedule.stoppedAt,
        nextDate: !isRunning
            ? null
            : from == null
            ? schedule.startDate
            : nextChargeDate(from, schedule.frequency),
        nextAmount: schedule.amount,
        built: accrual?.amount ?? 0,
      );
    } else {
      final rate = parent?.interestRate ?? 0;
      final principal = parent == null ? 0.0 : principalOn(parent, input.now);
      type = parent?.type ?? (records.isEmpty ? 'GAVE' : records.first.type);
      final isRunning =
          parent != null && rate > 0 && parent.interestStoppedAt == null;
      final each = principal * rate / 100;
      var covered = parent?.date ?? today;
      for (final date in [
        parent?.lastInterestCalculatedDate,
        for (final t in records) t.date,
      ]) {
        if (date != null && date.isAfter(covered)) covered = date;
      }
      final accrual = parent == null
          ? null
          : interestAccrual(
              parent,
              records,
              now: input.now,
              payments: input.payments,
            );
      item = ChargeItem(
        rate: rate > 0 ? rate : null,
        ratePeriod: parent?.interestPeriod,
        principal: principal,
        value: value,
        pending: unpaid,
        monthly: isRunning ? _monthly(each, parent.interestPeriod) : 0,
        running: isRunning,
        stoppedAt: parent?.interestStoppedAt,
        nextDate: isRunning && parent.interestPeriod != null
            ? nextChargeDate(covered, parent.interestPeriod!)
            : null,
        nextAmount: each,
        built: accrual?.amount ?? 0,
      );
    }
    (sides[(customerId, type)] ??= []).add(item);
  }

  List<ChargeGroup> side(String type) {
    final groups = <ChargeGroup>[];
    for (final entry in sides.entries) {
      if (entry.key.$2 != type) continue;
      final total = entry.value.fold(0.0, (sum, i) => sum + i.value);
      if (total <= 0) continue;
      // Running ones first, then whatever else earned in the period.
      final items = entry.value.where((i) => i.running || i.value > 0).toList()
        ..sort((a, b) {
          if (a.running != b.running) return a.running ? -1 : 1;
          return b.value.compareTo(a.value);
        });
      groups.add(ChargeGroup(entry.key.$1, names[entry.key.$1]!, total, items));
    }
    return groups..sort((a, b) => b.value.compareTo(a.value));
  }

  // Who owes what today.
  List<Share> shares(bool owed) => [
    for (final entry in balances.entries)
      if (owed ? entry.value > 0.005 : entry.value < -0.005)
        Share(entry.key, names[entry.key]!, entry.value.abs()),
  ]..sort((a, b) => b.amount.compareTo(a.amount));

  // How old the money owed is: what came in settles the oldest first.
  final ages = List<double>.filled(4, 0);
  final followUps = <FollowUp>[];
  final byCustomer = <String, List<Transaction>>{};
  for (final t in entries) {
    (byCustomer[t.customerId] ??= []).add(t);
  }
  for (final share in shares(true)) {
    final owed = <(double, DateTime)>[];
    var head = 0;
    var credit = 0.0;
    DateTime? lastGot;
    for (final t in byCustomer[share.customerId]!) {
      if (t.type == 'GOT') lastGot = dayOf(t);
      if (t.due <= 0) continue;
      if (t.type == 'GAVE') {
        final used = credit < t.due ? credit : t.due;
        credit -= used;
        if (t.due - used > 0.005) owed.add((t.due - used, dayOf(t)));
      } else {
        var left = t.due;
        while (left > 0.005 && head < owed.length) {
          final (amount, date) = owed[head];
          if (left >= amount - 0.005) {
            left -= amount;
            head++;
          } else {
            owed[head] = (amount - left, date);
            left = 0;
          }
        }
        if (left > 0) credit += left;
      }
    }
    for (var i = head; i < owed.length; i++) {
      final (amount, date) = owed[i];
      final age = _daysBetween(date, today);
      ages[age <= 30
              ? 0
              : age <= 90
              ? 1
              : age <= 180
              ? 2
              : 3] +=
          amount;
    }
    for (final p in input.payments) {
      if (p.customerId != share.customerId) continue;
      if (byId[p.transactionId]?.type != 'GAVE') continue;
      final paid = p.paidAt.isAfter(today) ? today : _day(p.paidAt);
      if (lastGot == null || paid.isAfter(lastGot)) lastGot = paid;
    }
    final since = lastGot ?? (head < owed.length ? owed[head].$2 : today);
    followUps.add(
      FollowUp(
        share.customerId,
        share.name,
        share.amount,
        _daysBetween(since, today),
        lastGot != null,
      ),
    );
  }
  followUps.sort((a, b) {
    final byDays = b.days.compareTo(a.days);
    return byDays != 0 ? byDays : b.amount.compareTo(a.amount);
  });

  return Report(
    earned: earned,
    paid: paid,
    due: due,
    year: year,
    months: months,
    earnFrom: side('GAVE'),
    payTo: side('GOT'),
    startBalance: startBalance,
    balance: balance,
    steps: steps,
    lent: lent,
    returned: returned,
    get: shares(true),
    give: shares(false),
    ages: ages,
    followUps: followUps.take(5).toList(),
  );
}
