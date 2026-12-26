import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show DateUtils;
import '../database/database.dart';
import 'accrual.dart';
import 'package:drift/drift.dart';
import 'package:intl/intl.dart';

class InterestService {
  final AppDatabase _db;

  InterestService(this._db);

  /// Checks all transactions and generates interest entries if due.
  Future<bool> checkAndGenerateInterest() async {
    bool totalChanges = false;
    try {
      final allTransactions = await _db.getAllTransactions();
      final interestTransactions = allTransactions
          .where(
            (t) =>
                t.interestRate != null &&
                (t.interestRate ?? 0.0) > 0 &&
                t.interestStoppedAt == null,
          )
          .toList();

      debugPrint(
        'InterestService: Found ${interestTransactions.length} transactions with interest settings.',
      );

      for (final parentTx in interestTransactions) {
        final changed = await _processTransactionInterest(parentTx);
        if (changed) totalChanges = true;
      }

      if (totalChanges) {
        await _db.recalculateAllBalances();
      }
    } catch (e, stack) {
      debugPrint(
        'InterestService: Critical error in checkAndGenerateInterest: $e',
      );
      debugPrint(stack.toString());
      rethrow;
    }

    return totalChanges;
  }

  /// Stops further interest on [loan]. Interest that has already fallen due is
  /// recorded first and stays payable. With [addAccrued], the interest built up
  /// since then is added as a final entry.
  Future<void> stopInterest(Transaction loan, {bool addAccrued = false}) async {
    await checkAndGenerateInterest();
    var current = await _db.getTransactionById(loan.id);
    if (current == null || current.interestStoppedAt != null) return;

    final now = DateTime.now();
    final part = addAccrued
        ? interestAccrual(
            current,
            await interestEntriesOf(current),
            now: now,
            payments: await _db.getPaymentsForCustomer(current.customerId),
          )
        : null;
    if (part != null) {
      await _db.insertTransaction(
        TransactionsCompanion(
          id: Value(_generateId()),
          customerId: Value(current.customerId),
          amount: Value(part.amount),
          type: Value(current.type),
          date: Value(now),
          notes: Value(
            'Interest (${current.interestRate}% '
            '${_getPeriodName(current.interestPeriod!)}) for '
            '${part.days} of ${part.totalDays}$partChargeMarker'
            '${DateFormat('dd MMM yyyy').format(now)}',
          ),
          isInterestEntry: const Value(true),
          parentTransactionId: Value(current.id),
        ),
      );
    }
    await _db.updateTransaction(
      current.copyWith(interestStoppedAt: Value(now)),
    );
    if (part != null) await _db.recalculateAllBalances();
  }

  /// Restarts interest on [loan].
  ///
  /// On the day it was stopped this undoes the stop: any amount added by
  /// stopping is removed and the due date stays as it was. On a later day, or
  /// if that amount is already paid, a new period starts today, so the stopped
  /// days are never charged.
  Future<void> resumeInterest(Transaction loan) async {
    final current = await _db.getTransactionById(loan.id);
    final stoppedAt = current?.interestStoppedAt;
    if (current == null || stoppedAt == null) return;

    final now = DateTime.now();
    final added = (await interestEntriesOf(current))
        .where(
          (t) =>
              DateUtils.isSameDay(t.date, stoppedAt) &&
              (t.notes ?? '').contains(partChargeMarker),
        )
        .toList();
    final undo =
        DateUtils.isSameDay(stoppedAt, now) &&
        added.every((t) => !t.isPaid && t.partPaid == 0);

    if (undo) {
      for (final entry in added) {
        await _db.deleteTransaction(entry);
      }
    }
    await _db.updateTransaction(
      current.copyWith(
        lastInterestCalculatedDate: undo
            ? Value(current.lastInterestCalculatedDate)
            : Value(DateUtils.dateOnly(now)),
        interestStoppedAt: const Value(null),
      ),
    );
    await _db.recalculateAllBalances();
    await checkAndGenerateInterest();
  }

  Future<List<Transaction>> interestEntriesOf(Transaction loan) async {
    final all = await _db.getTransactionsForCustomer(loan.customerId);
    return all
        .where(
          (t) =>
              t.parentTransactionId == loan.id && (t.isInterestEntry ?? false),
        )
        .toList();
  }

  /// Turns interest off on a loan that has already been charged.
  ///
  /// With [remove] false, interest is only stopped: every entry stays.
  /// With [remove] true, unpaid entries are deleted as added by mistake. Paid
  /// ones are never deleted; if there are any, the loan stays as a stopped loan
  /// so they still have something to belong to.
  Future<void> turnOffInterest(
    Transaction loan, {
    required bool remove,
    bool addAccrued = false,
  }) async {
    var current = await _db.getTransactionById(loan.id);
    if (current == null) return;
    var entries = await interestEntriesOf(current);

    if (remove) {
      for (final entry in entries.where((t) => !t.isPaid && t.partPaid == 0)) {
        await _db.deleteTransaction(entry);
      }
      entries = entries.where((t) => t.isPaid || t.partPaid > 0).toList();
      if (entries.isEmpty) {
        await _db.updateTransaction(
          current.copyWith(
            interestRate: const Value(null),
            interestPeriod: const Value(null),
            lastInterestCalculatedDate: const Value(null),
            interestStoppedAt: const Value(null),
          ),
        );
        await _db.recalculateAllBalances();
        return;
      }
    } else if (current.interestRate != null) {
      await stopInterest(current, addAccrued: addAccrued);
      return;
    }

    // Either paid history remains, or an earlier edit already dropped the rate.
    final latest = entries.isEmpty ? null : entries.last;
    await _db.updateTransaction(
      current.copyWith(
        interestRate: Value(current.interestRate ?? _rateFrom(current, latest)),
        interestPeriod: Value(current.interestPeriod ?? _periodFrom(latest)),
        interestStoppedAt: Value(current.interestStoppedAt ?? DateTime.now()),
      ),
    );
    await _db.recalculateAllBalances();
  }

  /// Entry notes read "Interest (2.0% Monthly) for ...".
  double? _rateFrom(Transaction loan, Transaction? entry) {
    if (entry == null || loan.amount == 0) return null;
    final match = RegExp(r'\(([0-9.]+)%').firstMatch(entry.notes ?? '');
    return double.tryParse(match?.group(1) ?? '') ??
        entry.amount * 100 / loan.amount;
  }

  String _periodFrom(Transaction? entry) {
    final note = entry?.notes ?? '';
    if (note.contains('% Daily')) return 'DAILY';
    if (note.contains('% Yearly')) return 'YEARLY';
    return 'MONTHLY';
  }

  /// The date up to which [loan] has already been charged. Existing interest
  /// entries count too, so losing or changing the stored calculation date can
  /// never add the same interest twice.
  Future<DateTime> _interestCoveredUntil(Transaction loan) async {
    var covered = loan.date;
    final entries = await _db.getTransactionsForCustomer(loan.customerId);
    for (final date in [
      loan.lastInterestCalculatedDate,
      for (final t in entries)
        if (t.parentTransactionId == loan.id && (t.isInterestEntry ?? false))
          t.date,
    ]) {
      if (date != null && date.isAfter(covered)) covered = date;
    }
    return covered;
  }

  Future<bool> _processTransactionInterest(Transaction parentTx) async {
    final period = parentTx.interestPeriod;
    final rate = parentTx.interestRate;

    if (period == null || rate == null) {
      debugPrint(
        'InterestService: Skipping transaction ${parentTx.id} - missing period or rate.',
      );
      return false;
    }

    final now = DateTime.now();
    final lastCalculated = await _interestCoveredUntil(parentTx);

    if (lastCalculated.isAfter(now)) return false;

    // Use a safe helper for next due date
    DateTime? nextDueDate = _getNextDueDate(lastCalculated, period);
    if (nextDueDate == null) return false;

    final payments = await _db.getPaymentsForCustomer(parentTx.customerId);
    bool changesMade = false;
    DateTime newLastCalculated = lastCalculated;
    DateTime currentStart = lastCalculated;

    debugPrint(
      'InterestService: Processing transaction ${parentTx.id} (Amount: ${parentTx.amount}, Rate: $rate%, Period: $period)',
    );

    // CATCH-UP LOGIC:
    while (nextDueDate != null &&
        (nextDueDate.isBefore(now) || nextDueDate.isAtSameMomentAs(now))) {
      final interestAmount = interestBetween(
        parentTx,
        currentStart,
        nextDueDate,
        payments: payments,
      );
      // Nothing is charged once the principal is back. The date is left
      // uncovered, so taking a repayment back brings the charge back.
      if (interestAmount < 0.005) {
        currentStart = nextDueDate;
        final following = _getNextDueDate(currentStart, period);
        if (following == null || !following.isAfter(currentStart)) break;
        nextDueDate = following;
        continue;
      }
      final periodName = _getPeriodName(period);

      String periodDetail;
      try {
        if (period == 'MONTHLY') {
          periodDetail = DateFormat('MMMM yyyy').format(currentStart);
        } else if (period == 'YEARLY') {
          periodDetail = DateFormat('yyyy').format(currentStart);
        } else {
          periodDetail = DateFormat('dd MMM yyyy').format(currentStart);
        }
      } catch (e) {
        debugPrint('InterestService: Date formatting error: $e');
        periodDetail = 'Unknown Period';
      }

      final note = "Interest ($rate% $periodName) for $periodDetail";

      final newTx = TransactionsCompanion(
        id: Value(_generateId()),
        customerId: Value(parentTx.customerId),
        amount: Value(interestAmount),
        type: Value(parentTx.type),
        date: Value(nextDueDate),
        notes: Value(note),
        interestRate: const Value(null),
        isInterestEntry: const Value(true),
        parentTransactionId: Value(parentTx.id),
      );

      await _db.insertTransaction(newTx);
      debugPrint(
        'InterestService: Generated interest entry for ${nextDueDate.toIso8601String()}',
      );

      currentStart = nextDueDate;
      newLastCalculated = nextDueDate;
      changesMade = true;

      nextDueDate = _getNextDueDate(currentStart, period);

      // Safety break to prevent infinite loops if date calculation fails or stays same
      if (nextDueDate != null && !nextDueDate.isAfter(newLastCalculated)) {
        debugPrint(
          'InterestService: WARNING: nextDueDate is not advancing! Breaking loop.',
        );
        break;
      }
    }

    if (changesMade) {
      final updatedParent = parentTx.copyWith(
        lastInterestCalculatedDate: Value(newLastCalculated),
      );
      await _db.updateTransaction(updatedParent);
    }

    return changesMade;
  }

  DateTime? _getNextDueDate(DateTime current, String period) {
    try {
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
    } catch (e) {
      debugPrint('InterestService: Error calculating next due date: $e');
      return null;
    }
  }

  String _getPeriodName(String period) {
    switch (period) {
      case 'DAILY':
        return 'Daily';
      case 'MONTHLY':
        return 'Monthly';
      case 'YEARLY':
        return 'Yearly';
      default:
        return '';
    }
  }

  String _generateId() {
    return DateTime.now().microsecondsSinceEpoch.toString();
  }
}
