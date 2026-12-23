import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatabook/core/database/database.dart';
import 'package:khatabook/core/services/accrual.dart';
import 'package:khatabook/core/services/interest_service.dart';
import 'package:khatabook/core/services/recurring_service.dart';

final now = DateTime.now();
// Ten days into a monthly period.
final started = DateTime(now.year, now.month, now.day - 10);

Future<AppDatabase> open() async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.insertCustomer(
    CustomersCompanion.insert(id: 'c', name: 'C', phoneNumber: ''),
  );
  return db;
}

Future<Transaction> addLoan(AppDatabase db) async {
  await db.insertTransaction(
    TransactionsCompanion.insert(
      id: 'loan',
      customerId: 'c',
      amount: 31000,
      type: 'GAVE',
      date: Value(started),
      interestRate: const Value(1),
      interestPeriod: const Value('MONTHLY'),
    ),
  );
  return (await db.getTransactionById('loan'))!;
}

void main() {
  test('interest builds up by the day without changing the ledger', () async {
    final db = await open();
    final loan = await addLoan(db);

    final part = interestAccrual(loan, [], now: now)!;
    expect(part.days, 10);
    expect(part.amount, (310 * 10 / part.totalDays * 100).round() / 100);
    expect(interestAccrual(loan, [], now: started), isNull);

    await InterestService(db).checkAndGenerateInterest();
    expect((await db.getTransactionsForCustomer('c')).length, 1);
  });

  test('stopping interest can keep the amount built up', () async {
    final db = await open();
    final loan = await addLoan(db);
    final service = InterestService(db);
    final part = interestAccrual(loan, [])!;

    await service.stopInterest(loan, addAccrued: true);
    final entry = (await service.interestEntriesOf(loan)).single;
    expect(entry.amount, part.amount);
    final stopped = (await db.getTransactionById('loan'))!;
    expect(interestAccrual(stopped, [entry]), isNull);

    // Stopping again charges nothing more.
    await service.stopInterest(stopped, addAccrued: true);
    expect((await service.interestEntriesOf(loan)).length, 1);
  });

  test('resuming interest the same day undoes the stop', () async {
    final db = await open();
    final loan = await addLoan(db);
    final service = InterestService(db);
    final before = interestAccrual(loan, [])!;

    await service.stopInterest(loan, addAccrued: true);
    await service.resumeInterest(loan);

    expect(await service.interestEntriesOf(loan), isEmpty);
    final resumed = (await db.getTransactionById('loan'))!;
    final after = interestAccrual(resumed, [])!;
    expect(after.dueDate, before.dueDate);
    expect(after.amount, before.amount);
  });

  test('a paid stop amount is never removed', () async {
    final db = await open();
    final loan = await addLoan(db);
    final service = InterestService(db);

    await service.stopInterest(loan, addAccrued: true);
    final entry = (await service.interestEntriesOf(loan)).single;
    await db.updateTransaction(entry.copyWith(isPaid: true));
    await service.resumeInterest(loan);

    expect((await service.interestEntriesOf(loan)).length, 1);
    final resumed = (await db.getTransactionById('loan'))!;
    expect(interestAccrual(resumed, [entry]), isNull);
  });

  test('resuming interest later starts a new period that day', () async {
    final db = await open();
    final loan = await addLoan(db);
    final service = InterestService(db);
    await service.stopInterest(loan);
    final stopped = (await db.getTransactionById('loan'))!;
    await db.updateTransaction(
      stopped.copyWith(
        interestStoppedAt: Value(now.subtract(const Duration(days: 3))),
      ),
    );

    await service.resumeInterest(loan);

    final resumed = (await db.getTransactionById('loan'))!;
    expect(
      resumed.lastInterestCalculatedDate,
      DateTime(now.year, now.month, now.day),
    );
    expect(interestAccrual(resumed, []), isNull);
  });

  test('stopping interest without the amount adds nothing', () async {
    final db = await open();
    final loan = await addLoan(db);
    await InterestService(db).stopInterest(loan);
    expect((await db.getTransactionsForCustomer('c')).length, 1);
  });

  test('stopping a recurring charge can keep the amount built up', () async {
    final db = await open();
    await db.insertRecurringTransaction(
      RecurringTransactionsCompanion.insert(
        id: 'r',
        customerId: 'c',
        amount: 3100,
        type: 'GAVE',
        note: 'Rent',
        frequency: 'MONTHLY',
        startDate: started,
        lastGeneratedDate: Value(started),
        linkedTransactionId: const Value('setup'),
      ),
    );
    Future<RecurringTransaction> rule() async =>
        (await db.getAllRecurringTransactions()).single;
    final part = recurringAccrual(await rule())!;
    expect(part.days, 10);

    await RecurringService.stop(db, 'r', addAccrued: true);
    final entry = (await db.getTransactionsForCustomer('c')).single;
    expect(entry.amount, part.amount);
    expect(recurringAccrual(await rule()), isNull);

    // Resuming the same day undoes it.
    await RecurringService.resume(db, 'r');
    expect(await db.getTransactionsForCustomer('c'), isEmpty);
    expect(recurringAccrual(await rule())!.amount, part.amount);

    // Resuming later keeps the amount and starts again that day.
    await RecurringService.stop(db, 'r', addAccrued: true);
    final added = (await db.getTransactionsForCustomer('c')).single;
    final earlier = now.subtract(const Duration(days: 3));
    await db.updateTransaction(added.copyWith(date: earlier));
    await db.updateRecurringTransaction(
      (await rule()).copyWith(stoppedAt: Value(earlier)),
    );
    await RecurringService.resume(db, 'r');
    expect((await db.getTransactionsForCustomer('c')).length, 1);
    expect(recurringAccrual(await rule()), isNull);
    expect((await rule()).stoppedAt, isNull);
  });
}
