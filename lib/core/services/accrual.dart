import '../database/database.dart';

/// Marks the entry added for part of a period when something is stopped.
const partChargeMarker = ' days till ';

/// How much of the next interest or recurring charge has built up so far.
///
/// It is only shown to the user. The full charge is still added on [dueDate],
/// and nothing here counts towards the balance.
class Accrual {
  final double amount;
  final double fullAmount;
  final int days;
  final int totalDays;
  final DateTime dueDate;

  const Accrual({
    required this.amount,
    required this.fullAmount,
    required this.days,
    required this.totalDays,
    required this.dueDate,
  });
}

/// Whole calendar days between two dates; UTC so a clock change cannot shorten
/// one.
int daysBetween(DateTime from, DateTime to) {
  DateTime day(DateTime d) => DateTime.utc(d.year, d.month, d.day);
  return day(to).difference(day(from)).inDays;
}

/// The principal of [loan] still out on [date]. A repayment counts from the day
/// it was made. Without [payments] this is what is out today.
double principalOn(
  Transaction loan,
  DateTime date, [
  Iterable<Payment> payments = const [],
]) {
  var principal = loan.amount - (loan.paidAmount ?? 0);
  for (final p in payments) {
    if (p.transactionId == loan.id && daysBetween(date, p.paidAt) > 0) {
      principal += p.amount;
    }
  }
  return principal > 0.004 ? principal : 0;
}

/// Interest on [loan] for the days from [from] to [to], as part of the period
/// that ends on [periodEnd]. It runs on the old principal up to the day of each
/// repayment and on the lower one from then.
double interestBetween(
  Transaction loan,
  DateTime from,
  DateTime to, {
  DateTime? periodEnd,
  Iterable<Payment> payments = const [],
}) {
  final rate = loan.interestRate ?? 0;
  final total = daysBetween(from, periodEnd ?? to);
  final days = daysBetween(from, to);
  if (rate <= 0 || total <= 0 || days <= 0) return 0;

  final paid = [
    for (final p in payments)
      if (p.transactionId == loan.id) p,
  ];
  // Untouched loans keep the exact figure they always had.
  if ((loan.paidAmount ?? 0) == 0 && paid.isEmpty) {
    return loan.amount * rate / 100 * days / total;
  }

  final cuts = [
    0,
    for (final p in paid)
      if (daysBetween(from, p.paidAt) > 0 && daysBetween(from, p.paidAt) < days)
        daysBetween(from, p.paidAt),
    days,
  ]..sort();
  var weighted = 0.0;
  for (var i = 1; i < cuts.length; i++) {
    final start = DateTime(from.year, from.month, from.day + cuts[i - 1]);
    weighted += principalOn(loan, start, paid) * (cuts[i] - cuts[i - 1]);
  }
  return (weighted * rate / total).roundToDouble() / 100;
}

/// The charge date that follows [current].
DateTime nextChargeDate(DateTime current, String period) {
  switch (period) {
    case 'DAILY':
      return current.add(const Duration(days: 1));
    case 'MONTHLY':
      return DateTime(current.year, current.month + 1, current.day);
    case 'YEARLY':
      return DateTime(current.year + 1, current.month, current.day);
    default:
      return current.add(const Duration(days: 30));
  }
}

/// Interest building up on [loan]. [entries] may hold any transactions; only
/// the loan's own interest entries are used. Null when nothing is building up.
Accrual? interestAccrual(
  Transaction loan,
  Iterable<Transaction> entries, {
  DateTime? now,
  Iterable<Payment> payments = const [],
}) {
  final rate = loan.interestRate;
  final period = loan.interestPeriod;
  if (rate == null || rate <= 0 || period == null) return null;
  if (loan.interestStoppedAt != null) return null;

  var from = loan.date;
  for (final date in [
    loan.lastInterestCalculatedDate,
    for (final t in entries)
      if (t.parentTransactionId == loan.id && (t.isInterestEntry ?? false))
        t.date,
  ]) {
    if (date != null && date.isAfter(from)) from = date;
  }
  final due = nextChargeDate(from, period);
  final totalDays = daysBetween(from, due);
  var days = daysBetween(from, now ?? DateTime.now());
  if (days > totalDays) days = totalDays;
  if (totalDays <= 0 || days <= 0) return null;

  final built = interestBetween(
    loan,
    from,
    DateTime(from.year, from.month, from.day + days),
    periodEnd: due,
    payments: payments,
  );
  final full = interestBetween(loan, from, due, payments: payments);
  if (full < 0.005) return null;
  return Accrual(
    amount: (built * 100).round() / 100,
    fullAmount: full,
    days: days,
    totalDays: totalDays,
    dueDate: due,
  );
}

/// The part of the next recurring charge that has built up. Null when the
/// schedule is stopped or has not started.
Accrual? recurringAccrual(RecurringTransaction schedule, {DateTime? now}) {
  final last = schedule.lastGeneratedDate;
  if (!schedule.isActive || last == null) return null;
  return _accrued(schedule.amount, last, schedule.frequency, now);
}

Accrual? _accrued(
  double fullAmount,
  DateTime from,
  String period,
  DateTime? now,
) {
  // Whole calendar days; UTC so a clock change cannot shorten one.
  DateTime day(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  final due = nextChargeDate(from, period);
  final totalDays = day(due).difference(day(from)).inDays;
  var days = day(now ?? DateTime.now()).difference(day(from)).inDays;
  if (days > totalDays) days = totalDays;
  if (totalDays <= 0 || days <= 0) return null;

  return Accrual(
    amount: (fullAmount * days / totalDays * 100).round() / 100,
    fullAmount: fullAmount,
    days: days,
    totalDays: totalDays,
    dueDate: due,
  );
}
