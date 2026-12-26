import 'package:intl/intl.dart';

import '../../core/database/database.dart';
import '../../core/services/accrual.dart';

/// A loan on interest or a recurring payment, shown as one ledger row that
/// holds all of its charges.
class LedgerItem {
  final Transaction parent;
  final RecurringTransaction? schedule;

  /// Interest or recurring charges, newest first.
  final List<Transaction> records;

  /// Money paid against the loan's principal or one of its charges.
  final List<Payment> payments;

  LedgerItem({
    required this.parent,
    required this.schedule,
    required this.records,
    this.payments = const [],
  });

  bool get isRecurring => parent.isRecurringParent;

  String get type => schedule?.type ?? parent.type;

  /// Loan principal, or the amount of one recurring payment.
  double get amount => isRecurring ? schedule?.amount ?? 0 : parent.amount;

  String get period =>
      (isRecurring ? schedule?.frequency : parent.interestPeriod) ?? 'MONTHLY';

  /// A loan whose principal has all come back.
  bool get repaid =>
      !isRecurring && parent.partPaid > 0 && parent.partPaid >= parent.amount;

  bool get stopped => isRecurring
      ? schedule == null || !schedule!.isActive
      : parent.interestStoppedAt != null || (parent.interestRate ?? 0) <= 0;

  List<Transaction> get pendingRecords =>
      records.where((t) => !t.isPaid && !t.isExcluded).toList();

  List<Transaction> get paidRecords =>
      records.where((t) => t.isPaid && !t.isExcluded).toList();

  List<Transaction> get excludedRecords =>
      records.where((t) => t.isExcluded).toList();

  double get pending => pendingRecords.fold(0, (total, t) => total + t.due);

  /// Settled on the charges, part payments included.
  double get paid => records
      .where((t) => !t.isExcluded)
      .fold(0, (total, t) => total + t.settled);
}

/// What is still owed on [t], with its direction.
double _signed(Transaction t) => t.type == 'GAVE' ? t.due : -t.due;

class LedgerRow {
  final Transaction tx;
  final LedgerItem? item;

  /// Unpaid total up to and including this row. A loan or recurring row also
  /// carries its own pending charges.
  final double balance;

  const LedgerRow(this.tx, this.item, this.balance);
}

class LedgerData {
  /// Newest first.
  final List<LedgerRow> rows;

  /// Every payment of the customer, oldest first.
  final List<Payment> payments;

  LedgerData(this.rows, [this.payments = const []]);

  List<Payment> paymentsOn(String transactionId) =>
      payments.where((p) => p.transactionId == transactionId).toList();

  bool get isEmpty => rows.isEmpty;

  /// Positive means "you'll get", negative "you'll give".
  double get total => rows.isEmpty ? 0 : rows.first.balance;

  Iterable<LedgerItem> get items =>
      rows.map((r) => r.item).whereType<LedgerItem>();

  double get pending => items.fold(0, (total, i) => total + i.pending);

  double get paid => items.fold(0, (total, i) => total + i.paid);

  /// Pending charges with their direction, to split the total.
  double get signedPending => items.fold(
    0,
    (total, i) =>
        total + i.pendingRecords.fold(0, (sum, t) => sum + _signed(t)),
  );

  LedgerRow? row(String id) {
    for (final r in rows) {
      if (r.tx.id == id) return r;
    }
    return null;
  }

  /// [transactions] must be newest first.
  factory LedgerData.build(
    List<Transaction> transactions,
    List<RecurringTransaction> schedules, [
    List<Payment> payments = const [],
  ]) {
    final ids = {for (final t in transactions) t.id};
    final children = <String, List<Transaction>>{};
    final top = <Transaction>[];
    for (final t in transactions) {
      final parent = t.parentTransactionId;
      if (parent != null && ids.contains(parent)) {
        children.putIfAbsent(parent, () => []).add(t);
      } else {
        top.add(t);
      }
    }

    var balance = 0.0;
    final rows = <LedgerRow>[];
    for (final t in top.reversed) {
      final records = children[t.id] ?? const <Transaction>[];
      final isItem =
          t.isRecurringParent ||
          (t.interestRate ?? 0) > 0 ||
          records.isNotEmpty;
      final item = isItem
          ? LedgerItem(
              parent: t,
              schedule: schedules
                  .where((s) => s.linkedTransactionId == t.id)
                  .firstOrNull,
              records: records,
              payments: [
                for (final p in payments)
                  if (p.transactionId == t.id ||
                      records.any((r) => r.id == p.transactionId))
                    p,
              ],
            )
          : null;
      if (!t.isRecurringParent && !t.isExcluded) {
        balance += _signed(t);
      }
      if (item != null) {
        balance += item.pendingRecords.fold(0.0, (sum, r) => sum + _signed(r));
      }
      rows.add(LedgerRow(t, item, balance));
    }
    return LedgerData(rows.reversed.toList(), payments);
  }
}

/// The coming charge of a running loan or recurring payment.
class Upcoming {
  final DateTime date;
  final double fullAmount;

  /// Built up so far.
  final double amount;
  final int days;

  /// 0 when the schedule has not started yet.
  final int totalDays;

  const Upcoming(
    this.date,
    this.fullAmount,
    this.amount,
    this.days,
    this.totalDays,
  );

  /// Null when [item] is stopped, or a repaid loan has nothing left to charge.
  static Upcoming? of(LedgerItem item, {DateTime? now}) {
    if (item.stopped) return null;
    final Accrual? part;
    final DateTime from;
    final double full;
    if (item.isRecurring) {
      final schedule = item.schedule!;
      full = schedule.amount;
      final last = schedule.lastGeneratedDate;
      if (last == null) {
        return Upcoming(schedule.startDate, full, 0, 0, 0);
      }
      from = last;
      part = recurringAccrual(schedule, now: now);
    } else {
      final loan = item.parent;
      var latest = loan.date;
      for (final date in [
        loan.lastInterestCalculatedDate,
        for (final t in item.records)
          if (t.isInterestEntry ?? false) t.date,
      ]) {
        if (date != null && date.isAfter(latest)) latest = date;
      }
      from = latest;
      part = interestAccrual(
        loan,
        item.records,
        now: now,
        payments: item.payments,
      );
      full = interestBetween(
        loan,
        from,
        nextChargeDate(from, item.period),
        payments: item.payments,
      );
      if (full < 0.005) return null;
    }
    DateTime day(DateTime d) => DateTime.utc(d.year, d.month, d.day);
    final due = nextChargeDate(from, item.period);
    return Upcoming(
      due,
      full,
      part?.amount ?? 0,
      part?.days ?? 0,
      day(due).difference(day(from)).inDays,
    );
  }
}

/// Indian grouping, with paise only when there are some.
String rupees(double amount) => NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: (amount - amount.roundToDouble()).abs() < 0.005 ? 0 : 2,
).format(amount.abs() < 0.005 ? 0 : amount);

/// 2.0 → "2", 1.5 → "1.5".
String rateText(double rate) =>
    rate == rate.roundToDouble() ? rate.toStringAsFixed(0) : '$rate';

/// "Interest (2.0% Monthly) for October 2026" reads as "Interest for October".
/// Notes the user wrote are left alone.
String chargeTitle(Transaction record, {DateTime? now}) {
  final note = record.notes ?? '';
  if (!note.startsWith('Interest (')) return note;
  return note
      .replaceFirst(RegExp(r' \([^)]*\)'), '')
      .replaceAll(' ${(now ?? DateTime.now()).year}', '');
}

/// Which charges [items] hold, to word the totals: "interest", "recurring"
/// or "both".
String chargeKind(Iterable<LedgerItem> items) {
  if (!items.any((i) => i.isRecurring)) return 'interest';
  return items.every((i) => i.isRecurring) ? 'recurring' : 'both';
}
