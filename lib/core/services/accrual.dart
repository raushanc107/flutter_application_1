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
  return _accrued(loan.amount * rate / 100, from, period, now);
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
