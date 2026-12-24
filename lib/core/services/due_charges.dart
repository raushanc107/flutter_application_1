import 'package:flutter/foundation.dart';

import '../database/database.dart';
import 'interest_service.dart';
import 'recurring_service.dart';

Future<void> _last = Future.value();

/// Adds the interest and recurring charges that have fallen due.
///
/// Calls run one after another, so a charge is never added twice.
Future<void> addDueCharges(AppDatabase database) =>
    _last = _last.then((_) => _add(database));

Future<void> _add(AppDatabase database) async {
  try {
    await InterestService(database).checkAndGenerateInterest();
  } catch (e, stack) {
    debugPrint('Error generating interest: $e');
    debugPrint(stack.toString());
  }

  try {
    await RecurringService.checkAndGenerateDueTransactions(database);
  } catch (e, stack) {
    debugPrint('Error generating recurring transactions: $e');
    debugPrint(stack.toString());
  }

  try {
    await database.recalculateAllBalances();
  } catch (e, stack) {
    debugPrint('Error recalculating customer balances: $e');
    debugPrint(stack.toString());
  }
}
