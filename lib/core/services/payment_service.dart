import 'package:drift/drift.dart' show Value;
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../database/database.dart';
import 'accrual.dart';
import 'due_charges.dart';

/// Whether [entry] is money lent or borrowed on interest, so that a payment can
/// go to its interest or its principal.
bool isLoanEntry(Transaction entry) =>
    (entry.interestRate ?? 0) > 0 && !(entry.isInterestEntry ?? false);

double _cents(double value) => (value * 100).round() / 100;

/// A charge already in the ledger that a late repayment makes smaller, or that
/// taking one back makes larger.
class ChargeChange {
  final Transaction charge;
  final double amount;

  const ChargeChange(this.charge, this.amount);
}

/// Marks the charge made for the last days of a loan when it is paid off. Its
/// id names the receipt that paid it off.
const closingPrefix = 'closing-';

/// The interest built up from the last charge to [paidAt], as the charge that
/// paying the loan off on that day adds. Null when there is none.
Transaction? _closingCharge(
  Transaction loan,
  List<Transaction> entries,
  List<Payment> payments,
  DateTime paidAt,
) {
  final period = loan.interestPeriod;
  if (period == null || loan.interestStoppedAt != null) return null;
  var from = loan.date;
  for (final date in [
    loan.lastInterestCalculatedDate,
    for (final t in _chargesOf(loan, entries)) t.date,
  ]) {
    if (date != null && date.isAfter(from)) from = date;
  }
  // A charge dated after the payment already covers these days.
  if (daysBetween(from, paidAt) <= 0) return null;
  final due = nextChargeDate(from, period);
  final amount = _cents(
    interestBetween(loan, from, paidAt, periodEnd: due, payments: payments),
  );
  if (amount < 0.005) return null;
  final name = period[0] + period.substring(1).toLowerCase();
  return Transaction(
    id: closingPrefix,
    customerId: loan.customerId,
    amount: amount,
    type: loan.type,
    date: paidAt,
    notes:
        'Interest (${loan.interestRate}% $name) for '
        '${daysBetween(from, paidAt)} of ${daysBetween(from, due)}'
        '$partChargeMarker${DateFormat('dd MMM yyyy').format(paidAt)}',
    parentTransactionId: loan.id,
    isInterestEntry: true,
    isRecurringParent: false,
    isPaid: false,
    isExcluded: false,
  );
}

/// What one receipt would do, worked out before it is saved.
class PaymentPlan {
  /// How much goes to each entry, oldest interest first.
  final List<(Transaction, double)> parts;
  final double toInterest;
  final double toPrincipal;

  /// Most that can be taken on this date.
  final double limit;

  /// Loans only.
  final double principalAfter;
  final double interestPendingAfter;
  final List<ChargeChange> changes;

  /// The charge for the days since the last one, when this pays the loan off.
  final Transaction? closing;

  /// What that charge is, or would be, whether or not it is waived.
  final double closingInterest;

  const PaymentPlan({
    required this.parts,
    required this.toInterest,
    required this.toPrincipal,
    required this.limit,
    this.principalAfter = 0,
    this.interestPendingAfter = 0,
    this.changes = const [],
    this.closing,
    this.closingInterest = 0,
  });
}

/// Charges of [loan], oldest first.
List<Transaction> _chargesOf(Transaction loan, Iterable<Transaction> entries) =>
    entries
        .where(
          (t) =>
              t.parentTransactionId == loan.id && (t.isInterestEntry ?? false),
        )
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));

/// The charges that come out differently once [loan] has [after] in place of
/// [before]. Only a charge nobody has paid towards, and whose amount is still
/// what was worked out, is touched.
List<ChargeChange> correctedCharges({
  required Transaction before,
  required Transaction after,
  required Iterable<Transaction> entries,
  required List<Payment> paymentsBefore,
  required List<Payment> paymentsAfter,
}) {
  final period = before.interestPeriod;
  if (period == null) return const [];
  final changes = <ChargeChange>[];
  var previous = before.date;
  for (final charge in _chargesOf(before, entries)) {
    final end = charge.date;
    final earliest = switch (period) {
      'DAILY' => DateTime(end.year, end.month, end.day - 1),
      'YEARLY' => DateTime(end.year - 1, end.month, end.day),
      _ => DateTime(end.year, end.month - 1, end.day),
    };
    final from = previous.isBefore(earliest) ? earliest : previous;
    previous = end;
    if (charge.isPaid || charge.partPaid > 0) continue;

    final partial = (charge.notes ?? '').contains(partChargeMarker);
    double worked(Transaction loan, List<Payment> payments) => _cents(
      interestBetween(
        loan,
        from,
        end,
        periodEnd: partial ? nextChargeDate(from, period) : null,
        payments: payments,
      ),
    );
    final was = worked(before, paymentsBefore);
    final now = worked(after, paymentsAfter);
    if ((charge.amount - was).abs() > 0.011) continue;
    if ((now - charge.amount).abs() < 0.005) continue;
    changes.add(ChargeChange(charge, now));
  }
  return changes;
}

/// Works out a receipt of [amount] against [entry]. [entries] and [payments]
/// are the customer's. With [interestFirst], a loan's pending interest up to
/// [paidAt] is cleared before its principal.
///
/// A receipt that pays the principal off also charges the interest up to that
/// day, unless [waive] is set.
PaymentPlan planPayment({
  required Transaction entry,
  required List<Transaction> entries,
  required List<Payment> payments,
  required double amount,
  required DateTime paidAt,
  bool interestFirst = true,
  bool waive = false,
}) {
  if (!isLoanEntry(entry)) {
    final used = amount > entry.due ? entry.due : amount;
    return PaymentPlan(
      parts: [if (used > 0) (entry, _cents(used))],
      toInterest: 0,
      toPrincipal: _cents(used),
      limit: entry.due,
    );
  }

  final pending = [
    for (final charge in _chargesOf(entry, entries))
      if (!charge.isExcluded && charge.due > 0) charge,
  ];
  final dueByThen = [
    for (final charge in pending)
      if (daysBetween(charge.date, paidAt) >= 0) charge,
  ];
  final interest = interestFirst
      ? dueByThen.fold(0.0, (sum, t) => sum + t.due)
      : 0.0;
  final principal = entry.due;
  // Enough to clear the loan itself.
  final clears =
      principal > 0 && amount >= _cents(interest + principal) - 0.005;

  Transaction paidDown(double toPrincipal) {
    final total = _cents(entry.partPaid + toPrincipal);
    return entry.copyWith(
      paidAmount: Value(total),
      isPaid: total >= entry.amount - 0.005,
    );
  }

  /// What the charges already in the ledger come to with that much repaid.
  List<ChargeChange> redo(double toPrincipal, Iterable<String> paid) {
    if (toPrincipal <= 0) return const [];
    return correctedCharges(
      before: entry,
      after: paidDown(toPrincipal),
      // Charges paid by this same receipt stay as they are.
      entries: entries.where((t) => !paid.contains(t.id)),
      paymentsBefore: payments,
      paymentsAfter: [
        ...payments,
        Payment(
          id: 'planned',
          groupId: 'planned',
          transactionId: entry.id,
          customerId: entry.customerId,
          amount: toPrincipal,
          paidAt: paidAt,
          recordedAt: paidAt,
        ),
      ],
    );
  }

  final closing = principal > 0
      ? _closingCharge(entry, entries, payments, paidAt)
      : null;
  // Charges dated after the payment, as paying off leaves them.
  final paidByThen = [for (final charge in dueByThen) charge.id];
  final atPayoff = redo(principal, interestFirst ? paidByThen : const []);
  double payoffDue(Transaction charge) {
    for (final change in atPayoff) {
      if (change.charge.id == charge.id) return change.amount;
    }
    return charge.due;
  }

  final later = [
    for (final charge in pending)
      if (!dueByThen.contains(charge)) charge,
  ];
  final closingDue = closing == null || waive ? 0.0 : closing.amount;
  final extra = interestFirst
      ? later.fold(closingDue, (sum, t) => sum + payoffDue(t))
      : 0.0;
  final limit = _cents(interest + principal + extra);

  var left = amount > limit ? limit : amount;
  final parts = <(Transaction, double)>[];
  var toInterest = 0.0;
  void pay(Transaction target, double owed) {
    if (left < 0.005) return;
    final used = _cents(left > owed ? owed : left);
    if (used <= 0) return;
    parts.add((target, used));
    left = _cents(left - used);
    if (target.id != entry.id) toInterest += used;
  }

  if (interestFirst) {
    for (final charge in dueByThen) {
      pay(charge, charge.due);
    }
  }
  final before = left;
  pay(entry, principal);
  final toPrincipal = _cents(before - left);
  if (interestFirst && clears) {
    for (final charge in later) {
      pay(charge, payoffDue(charge));
    }
    if (closing != null && !waive) pay(closing, closing.amount);
  }

  final changes = redo(toPrincipal, [
    for (final part in parts)
      if (dueByThen.contains(part.$1)) part.$1.id,
  ]);

  var stillPending = pending.fold(0.0, (sum, charge) {
    var owed = charge.due;
    for (final change in changes) {
      if (change.charge.id == charge.id) owed = change.amount;
    }
    for (final part in parts) {
      if (part.$1.id == charge.id) owed -= part.$2;
    }
    return sum + owed;
  });
  if (clears && closing != null && !waive) {
    stillPending += closing.amount;
    for (final part in parts) {
      if (part.$1.id == closingPrefix) stillPending -= part.$2;
    }
  }

  return PaymentPlan(
    parts: parts,
    toInterest: _cents(toInterest),
    toPrincipal: toPrincipal,
    limit: limit,
    principalAfter: paidDown(toPrincipal).due,
    interestPendingAfter: _cents(stillPending),
    changes: changes,
    closing: clears && closing != null && !waive ? closing : null,
    closingInterest: clears && closing != null ? closing.amount : 0,
  );
}

/// Saves and takes back payments.
class PaymentService {
  final AppDatabase _db;

  PaymentService(this._db);

  Future<void> record({
    required String entryId,
    required double amount,
    required DateTime paidAt,
    bool interestFirst = true,
    bool waive = false,
    String? note,
  }) async {
    await addDueCharges(_db);
    await _db.transaction(() async {
      final entry = await _db.getTransactionById(entryId);
      if (entry == null) return;
      final plan = planPayment(
        entry: entry,
        entries: await _db.getTransactionsForCustomer(entry.customerId),
        payments: await _db.getPaymentsForCustomer(entry.customerId),
        amount: amount,
        paidAt: paidAt,
        interestFirst: interestFirst,
        waive: waive,
      );
      if (amount <= 0 || amount > plan.limit + 0.005) {
        throw ArgumentError('Payment of $amount is more than ${plan.limit}');
      }
      final group = const Uuid().v4();
      // Charges are settled before anything is paid towards them.
      for (final change in plan.changes) {
        await _db.correctCharge(change.charge, change.amount);
      }
      final closingId = '$closingPrefix$group';
      if (plan.closing case final charge?) {
        await _db.insertTransaction(
          charge.toCompanion(false).copyWith(id: Value(closingId)),
        );
      } else if (waive && plan.closingInterest > 0) {
        final all = await _db.getTransactionsForCustomer(entry.customerId);
        final charge = _closingCharge(
          entry,
          all,
          await _db.getPaymentsForCustomer(entry.customerId),
          paidAt,
        );
        if (charge != null) {
          await _db.insertWaivedCharge(
            charge
                .toCompanion(false)
                .copyWith(
                  id: Value(closingId),
                  amount: const Value(0),
                  isPaid: const Value(true),
                  notes: Value(
                    charge.notes!.replaceFirst(') for ', ') waived, '),
                  ),
                ),
            charge.amount,
          );
        }
      }
      for (final (target, part) in plan.parts) {
        await _db.addPayment(
          id: const Uuid().v4(),
          groupId: group,
          transactionId: target.id == closingPrefix ? closingId : target.id,
          amount: part,
          paidAt: paidAt,
          note: note,
        );
      }
    });
    await _db.recalculateAllBalances();
  }

  /// Pays whatever is left, or takes back what was paid.
  Future<void> setPaid(Transaction entry, bool paid) async {
    final current = await _db.getTransactionById(entry.id);
    if (current == null) return;
    if (paid) {
      if (current.due > 0 && !isLoanEntry(current)) {
        final id = const Uuid().v4();
        await _db.addPayment(
          id: id,
          groupId: id,
          transactionId: current.id,
          amount: current.due,
          paidAt: DateTime.now(),
        );
      } else {
        await _db.updateTransaction(current.copyWith(isPaid: true));
      }
    } else {
      await _takeBack(transactionId: current.id);
      // Marked paid before payments were recorded.
      final after = await _db.getTransactionById(current.id);
      if (after != null && after.isPaid) {
        await _db.updateTransaction(after.copyWith(isPaid: false));
      }
    }
    await _db.recalculateAllBalances();
  }

  /// Takes back one receipt, with any interest it had cleared.
  Future<void> remove(String groupId) async {
    await _takeBack(groupId: groupId);
    await _db.recalculateAllBalances();
    await addDueCharges(_db);
  }

  Future<void> _takeBack({String? groupId, String? transactionId}) =>
      _db.transaction(() async {
        final all = await _db.getAllPayments();
        final gone = all.where(
          (p) => groupId != null
              ? p.groupId == groupId
              : p.transactionId == transactionId,
        );
        final loans = <String, Transaction>{};
        for (final payment in gone) {
          final entry = await _db.getTransactionById(payment.transactionId);
          if (entry != null && isLoanEntry(entry)) loans[entry.id] = entry;
        }
        await _db.removePayments(
          groupId: groupId,
          transactionId: transactionId,
        );
        final left = await _db.getAllPayments();
        for (final before in loans.values) {
          final after = await _db.getTransactionById(before.id);
          if (after == null) continue;
          // The loan is owed again, so it was not closed after all. A charge
          // for its last days goes unless money is recorded against it.
          if (after.due > 0) {
            for (final charge in await _db.getTransactionsForCustomer(
              before.customerId,
            )) {
              if (charge.parentTransactionId == before.id &&
                  charge.id.startsWith(closingPrefix) &&
                  charge.partPaid == 0) {
                await _db.deleteTransaction(charge);
              }
            }
          }
          final changes = correctedCharges(
            before: before,
            after: after,
            entries: await _db.getTransactionsForCustomer(before.customerId),
            paymentsBefore: all,
            paymentsAfter: left,
          );
          for (final change in changes) {
            await _db.correctCharge(change.charge, change.amount);
          }
        }
      });
}
