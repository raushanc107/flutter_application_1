/// Which due date notifications to hand to the phone, worked out from the
/// ledger. Pure, so that it can be tested without a phone.
library;

import '../../database/database.dart';
import '../accrual.dart';

/// Notifications are about charges to collect or to pay.
class DueCharge {
  final String customerId, name;
  final double amount;

  /// True when the user gets this money.
  final bool collect;

  /// The loan an interest charge is on; null for a recurring payment.
  final double? principal;

  /// The note of a recurring payment.
  final String note;
  final DateTime day;

  const DueCharge({
    required this.customerId,
    required this.name,
    required this.amount,
    required this.collect,
    required this.day,
    this.principal,
    this.note = '',
  });
}

class Reminder {
  final DateTime at;

  /// True for the second notice about something still unpaid.
  final bool followUp;

  /// What falls due, for [followUp] on the day three days before [at].
  final List<DueCharge> charges;

  const Reminder(this.at, this.followUp, this.charges);

  /// The one customer concerned, or null when there are several.
  String? get customerId {
    final ids = {for (final c in charges) c.customerId};
    return ids.length == 1 ? ids.single : null;
  }
}

/// Days after the due date that an unpaid charge is mentioned again.
const followUpDays = 3;

/// iPhones hold 64 scheduled notifications for an app.
const maxReminders = 60;

/// The coming notifications, soonest first, at [minutes] after midnight.
///
/// At most one a day for what falls due and one for what is still unpaid.
/// Charges not yet in the ledger are projected from the running loans and
/// recurring payments.
List<Reminder> planReminders({
  required List<Customer> customers,
  required List<Transaction> transactions,
  required List<RecurringTransaction> schedules,
  required DateTime now,
  required int minutes,
}) {
  DateTime at(DateTime d) =>
      DateTime(d.year, d.month, d.day, minutes ~/ 60, minutes % 60);
  DateTime later(DateTime d) => DateTime(d.year, d.month, d.day + followUpDays);
  final horizon = DateTime(now.year + 1, now.month, now.day);

  final charges = openCharges(
    customers: customers,
    transactions: transactions,
    schedules: schedules,
    include: (date) => at(date).isAfter(now),
    horizon: horizon,
  );

  final byDay = <DateTime, List<DueCharge>>{};
  for (final charge in charges) {
    (byDay[charge.day] ??= []).add(charge);
  }
  final reminders = <Reminder>[
    for (final MapEntry(key: date, value: due) in byDay.entries) ...[
      if (at(date).isAfter(now)) Reminder(at(date), false, due),
      if (at(later(date)).isAfter(now)) Reminder(at(later(date)), true, due),
    ],
  ]..sort((a, b) => a.at.compareTo(b.at));
  return reminders.take(maxReminders).toList();
}

/// What is unpaid in the ledger, followed by what the running loans and
/// recurring payments will charge up to [horizon], on the dates [include]
/// accepts.
List<DueCharge> openCharges({
  required List<Customer> customers,
  required List<Transaction> transactions,
  required List<RecurringTransaction> schedules,
  required bool Function(DateTime date) include,
  required DateTime horizon,
}) {
  DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);

  final names = {
    for (final c in customers)
      if (!c.isExcluded) c.id: c.name,
  };
  final byId = {for (final t in transactions) t.id: t};
  final scheduleByParent = {
    for (final s in schedules)
      if (s.linkedTransactionId != null) s.linkedTransactionId!: s,
  };
  final charges = <DueCharge>[];

  // What is already in the ledger and unpaid.
  final children = <String, List<Transaction>>{};
  for (final t in transactions) {
    final parent = t.parentTransactionId;
    if (parent != null) (children[parent] ??= []).add(t);
    final schedule = parent == null ? null : scheduleByParent[parent];
    final isCharge =
        (t.isInterestEntry ?? false) ||
        schedule != null ||
        (byId[parent]?.isRecurringParent ?? false);
    if (!isCharge || t.isPaid || t.isExcluded) continue;
    final name = names[t.customerId];
    if (name == null) continue;
    charges.add(
      DueCharge(
        customerId: t.customerId,
        name: name,
        amount: t.due,
        collect: t.type == 'GAVE',
        day: day(t.date),
        principal: (t.isInterestEntry ?? false)
            ? byId[parent] == null
                  ? null
                  : principalOn(byId[parent]!, DateTime.now())
            : null,
        note: schedule?.note ?? '',
      ),
    );
  }

  /// Adds the dates from [first] that have not been charged yet.
  void project(DateTime first, String period, DueCharge Function(DateTime) of) {
    var date = first;
    var added = 0;
    // A daily charge alone would otherwise fill the whole year.
    while (!date.isAfter(horizon) && added < maxReminders) {
      if (include(date)) {
        charges.add(of(day(date)));
        added++;
      }
      final next = nextChargeDate(date, period);
      if (!next.isAfter(date)) break;
      date = next;
    }
  }

  // Loans still earning interest.
  for (final loan in transactions) {
    final rate = loan.interestRate;
    final period = loan.interestPeriod;
    final name = names[loan.customerId];
    if (name == null || loan.isExcluded) continue;
    if (rate == null || rate <= 0 || period == null) continue;
    if (loan.interestStoppedAt != null) continue;
    final principal = principalOn(loan, DateTime.now());
    if (principal <= 0) continue;
    var covered = loan.date;
    for (final date in [
      loan.lastInterestCalculatedDate,
      for (final t in children[loan.id] ?? const <Transaction>[])
        if (t.isInterestEntry ?? false) t.date,
    ]) {
      if (date != null && date.isAfter(covered)) covered = date;
    }
    project(
      nextChargeDate(covered, period),
      period,
      (date) => DueCharge(
        customerId: loan.customerId,
        name: name,
        amount: principal * rate / 100,
        collect: loan.type == 'GAVE',
        principal: principal,
        day: date,
      ),
    );
  }

  // Running recurring payments.
  for (final s in schedules) {
    final name = names[s.customerId];
    if (name == null || !s.isActive) continue;
    final last = s.lastGeneratedDate;
    project(
      last == null ? day(s.startDate) : nextChargeDate(last, s.frequency),
      s.frequency,
      (date) => DueCharge(
        customerId: s.customerId,
        name: name,
        amount: s.amount,
        collect: s.type == 'GAVE',
        note: s.note,
        day: date,
      ),
    );
  }

  return charges;
}
