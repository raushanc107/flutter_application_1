import 'package:drift/drift.dart';
import '../database/database.dart';
import 'accrual.dart';
import 'package:uuid/uuid.dart';

class RecurringService {
  static Future<void> checkAndGenerateDueTransactions(AppDatabase db) async {
    final activeRecurring = await db.getAllActiveRecurringTransactions();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    for (final recurring in activeRecurring) {
      // Determine the reference date for calculation
      // If never generated, use startDate (minus one frequency step to start checking from startDate)
      // Actually, if never generated, we should check if startDate is today or in past.

      DateTime nextDueDate;
      if (recurring.lastGeneratedDate != null) {
        nextDueDate = _calculateNextDate(
          recurring.lastGeneratedDate!,
          recurring.frequency,
        );
      } else {
        // First time generation.
        // If start date is today or past, it's due.
        // We set nextDueDate to startDate so the loop catches it.
        nextDueDate = DateTime(
          recurring.startDate.year,
          recurring.startDate.month,
          recurring.startDate.day,
        );
      }

      // Allow generation if nextDueDate is today or in the past
      while (nextDueDate.isBefore(today) ||
          nextDueDate.isAtSameMomentAs(today)) {
        // Create Transaction
        final transaction = TransactionsCompanion(
          id: Value(const Uuid().v4()),
          customerId: Value(recurring.customerId),
          amount: Value(recurring.amount),
          type: Value(recurring.type),
          date: Value(nextDueDate),
          notes: Value(
            _generateNote(recurring.note, nextDueDate, recurring.frequency),
          ),
          // Link generated transaction to the parent "setup" transaction
          parentTransactionId: Value(recurring.linkedTransactionId),
        );

        await db.insertTransaction(transaction);

        // Update the recurring record
        await db.updateRecurringTransaction(
          recurring.copyWith(lastGeneratedDate: Value(nextDueDate)),
        );

        // Calculate next iteration
        nextDueDate = _calculateNextDate(nextDueDate, recurring.frequency);
      }
    }
  }

  /// Stops a recurring schedule. Charges already due are recorded first and
  /// stay payable. With [addAccrued], the part of the next charge built up so
  /// far is added as a final entry.
  static Future<void> stop(
    AppDatabase db,
    String scheduleId, {
    bool addAccrued = false,
  }) async {
    await checkAndGenerateDueTransactions(db);
    var schedule = await _find(db, scheduleId);
    if (schedule == null || !schedule.isActive) return;

    final now = DateTime.now();
    final part = addAccrued ? recurringAccrual(schedule, now: now) : null;
    if (part != null) {
      await db.insertTransaction(
        TransactionsCompanion(
          id: Value(const Uuid().v4()),
          customerId: Value(schedule.customerId),
          amount: Value(part.amount),
          type: Value(schedule.type),
          date: Value(now),
          notes: Value(
            '${schedule.note} - ${part.days} of ${part.totalDays}'
            '$partChargeMarker${now.day}/${now.month}/${now.year}',
          ),
          parentTransactionId: Value(schedule.linkedTransactionId),
        ),
      );
    }
    await db.updateRecurringTransaction(
      schedule.copyWith(isActive: false, stoppedAt: Value(now)),
    );
    if (part != null) await db.recalculateAllBalances();
  }

  /// Restarts a schedule.
  ///
  /// On the day it was stopped this undoes the stop: any amount added by
  /// stopping is removed and the due date stays as it was. On a later day, or
  /// if that amount is already paid, a new period starts today, so the stopped
  /// days are never charged.
  static Future<void> resume(AppDatabase db, String scheduleId) async {
    final schedule = await _find(db, scheduleId);
    if (schedule == null || schedule.isActive) return;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    bool sameDay(DateTime a, DateTime b) =>
        a.year == b.year && a.month == b.month && a.day == b.day;

    final stoppedAt = schedule.stoppedAt;
    final added = stoppedAt == null
        ? <Transaction>[]
        : (await db.getTransactionsForCustomer(schedule.customerId))
              .where(
                (t) =>
                    t.parentTransactionId == schedule.linkedTransactionId &&
                    sameDay(t.date, stoppedAt) &&
                    (t.notes ?? '').contains(partChargeMarker),
              )
              .toList();
    final undo =
        stoppedAt != null &&
        sameDay(stoppedAt, now) &&
        added.every((t) => !t.isPaid && t.partPaid == 0);

    if (undo) {
      for (final entry in added) {
        await db.deleteTransaction(entry);
      }
    }
    // A schedule that has not started yet keeps its own first date.
    final startsLater =
        schedule.lastGeneratedDate == null && schedule.startDate.isAfter(now);
    await db.updateRecurringTransaction(
      schedule.copyWith(
        isActive: true,
        stoppedAt: const Value(null),
        lastGeneratedDate: Value(
          undo || startsLater ? schedule.lastGeneratedDate : today,
        ),
      ),
    );
    await db.recalculateAllBalances();
    await checkAndGenerateDueTransactions(db);
  }

  static Future<RecurringTransaction?> _find(AppDatabase db, String id) async {
    final all = await db.getAllRecurringTransactions();
    return all.where((r) => r.id == id).firstOrNull;
  }

  static DateTime _calculateNextDate(DateTime current, String frequency) {
    switch (frequency) {
      case 'DAILY':
        return current.add(const Duration(days: 1));
      case 'MONTHLY':
        // Handle month overflow (e.g., Jan 31 -> Feb 28)
        // DateTime handles this by moving to March, but for rent we usually want the last day or same day.
        // Standard DateTime(2024, 1, 31).add(month) -> DateTime(2024, 2, 31) -> March 2 (leap) or March 3?
        // Let's use a safer approach if needed, but for MVP standard add month logic:
        // DateTime(year, month + 1, day)
        return DateTime(current.year, current.month + 1, current.day);
      case 'YEARLY':
        return DateTime(current.year + 1, current.month, current.day);
      default:
        return current.add(const Duration(days: 30));
    }
  }

  static String _generateNote(
    String baseNote,
    DateTime date,
    String frequency,
  ) {
    if (frequency == 'MONTHLY') {
      // e.g. "Shop Rent - Jan 2026"
      // We need manually format or use intl.
      // Since this is a service, passing context for localization is hard.
      // We'll stick to English/Standard format or simple concatenation.
      const months = [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ];
      final month = months[date.month - 1];
      return "$baseNote - $month ${date.year}";
    } else if (frequency == 'YEARLY') {
      return "$baseNote - ${date.year}";
    } else {
      // Daily
      return "$baseNote - ${date.day}/${date.month}";
    }
  }
}
