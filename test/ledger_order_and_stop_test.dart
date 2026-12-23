import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatabook/core/database/database.dart';
import 'package:khatabook/core/services/interest_service.dart';
import 'package:khatabook/core/services/recurring_service.dart';

void main() {
  test('entries in the same minute list newest first', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.insertCustomer(
      CustomersCompanion.insert(id: 'c', name: 'C', phoneNumber: ''),
    );
    final sameMinute = DateTime(2026, 12, 13, 10, 5);
    for (final id in ['first', 'second', 'third']) {
      await db.insertTransaction(
        TransactionsCompanion.insert(
          id: id,
          customerId: 'c',
          amount: 100,
          type: 'GAVE',
          date: Value(sameMinute),
        ),
      );
    }

    final shown = await db.watchTransactionsForCustomer('c').first;
    expect(shown.map((t) => t.id), ['third', 'second', 'first']);

    final oldestFirst = await db.getTransactionsForCustomer('c');
    expect(oldestFirst.map((t) => t.id), ['first', 'second', 'third']);
  });

  test(
    'stopping interest keeps dues; resume skips the stopped months',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db.insertCustomer(
        CustomersCompanion.insert(id: 'c', name: 'C', phoneNumber: ''),
      );
      final now = DateTime.now();
      await db.insertTransaction(
        TransactionsCompanion.insert(
          id: 'loan',
          customerId: 'c',
          amount: 1000,
          type: 'GAVE',
          date: Value(DateTime(now.year, now.month - 3, now.day)),
          interestRate: const Value(1),
          interestPeriod: const Value('MONTHLY'),
        ),
      );
      final service = InterestService(db);
      Future<int> entries() async =>
          (await db.getTransactionsForCustomer('c')).length - 1;
      Future<Transaction> loan() async =>
          (await db.getTransactionById('loan'))!;

      await service.stopInterest(await loan());
      final due = await entries();
      expect(due, greaterThanOrEqualTo(2));
      expect((await loan()).interestStoppedAt, isNotNull);

      // Pretend it has been stopped for months.
      await db.updateTransaction(
        (await loan()).copyWith(
          lastInterestCalculatedDate: Value(
            DateTime(now.year, now.month - 8, now.day),
          ),
        ),
      );
      await service.checkAndGenerateInterest();
      expect(await entries(), due);

      await service.resumeInterest(await loan());
      expect((await loan()).interestStoppedAt, isNull);
      // At most the charge falling due today is added.
      expect(await entries(), lessThanOrEqualTo(due + 1));
    },
  );

  test(
    'stopping a recurring payment keeps dues; resume does not backfill',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db.insertCustomer(
        CustomersCompanion.insert(id: 'c', name: 'C', phoneNumber: ''),
      );
      final now = DateTime.now();
      await db.insertRecurringTransaction(
        RecurringTransactionsCompanion.insert(
          id: 'r',
          customerId: 'c',
          amount: 500,
          type: 'GAVE',
          frequency: 'DAILY',
          startDate: DateTime(now.year, now.month, now.day - 2),
          note: 'Rent',
        ),
      );
      Future<int> entries() async =>
          (await db.getTransactionsForCustomer('c')).length;

      await RecurringService.stop(db, 'r');
      expect(await entries(), 3);

      await db.updateRecurringTransaction(
        (await db.getAllRecurringTransactions()).single.copyWith(
          lastGeneratedDate: Value(DateTime(now.year, now.month, now.day - 10)),
          stoppedAt: Value(DateTime(now.year, now.month, now.day - 10)),
        ),
      );
      await RecurringService.checkAndGenerateDueTransactions(db);
      expect(await entries(), 3);

      await RecurringService.resume(db, 'r');
      // Nothing for the skipped days; a new period starts today.
      expect(await entries(), 3);
      expect((await db.getAllRecurringTransactions()).single.isActive, isTrue);
    },
  );

  test('upgrading a v7 database adds the column and keeps entries', () async {
    final dir = await Directory.systemTemp.createTemp('khatabook_v7');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/db.sqlite');

    final old = AppDatabase(NativeDatabase(file));
    await old.insertCustomer(
      CustomersCompanion.insert(id: 'c', name: 'C', phoneNumber: ''),
    );
    await old.insertTransaction(
      TransactionsCompanion.insert(
        id: 't',
        customerId: 'c',
        amount: 100,
        type: 'GAVE',
      ),
    );
    await old.customStatement(
      'ALTER TABLE transactions DROP COLUMN interest_stopped_at',
    );
    await old.customStatement(
      'ALTER TABLE recurring_transactions DROP COLUMN stopped_at',
    );
    await old.customStatement('PRAGMA user_version = 7');
    await old.close();

    final upgraded = AppDatabase(NativeDatabase(file));
    addTearDown(upgraded.close);
    final entry = (await upgraded.getTransactionsForCustomer('c')).single;
    expect(entry.amount, 100);
    expect(entry.interestStoppedAt, isNull);
    expect(await upgraded.getAllRecurringTransactions(), isEmpty);
  });

  test('editing a loan never adds the same interest twice', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.insertCustomer(
      CustomersCompanion.insert(id: 'c', name: 'C', phoneNumber: ''),
    );
    final now = DateTime.now();
    await db.insertTransaction(
      TransactionsCompanion.insert(
        id: 'loan',
        customerId: 'c',
        amount: 1000,
        type: 'GAVE',
        date: Value(DateTime(now.year, now.month - 3, now.day)),
        interestRate: const Value(1),
        interestPeriod: const Value('MONTHLY'),
      ),
    );
    final service = InterestService(db);
    Future<int> count() async =>
        (await db.getTransactionsForCustomer('c')).length;

    await service.checkAndGenerateInterest();
    final before = await count();
    expect(before, greaterThan(1));

    // What saving the edit form used to do: forget how far interest had run.
    final loan = (await db.getTransactionById('loan'))!;
    await db.updateTransaction(
      loan.copyWith(
        notes: const Value('new note'),
        lastInterestCalculatedDate: const Value(null),
      ),
    );
    await service.checkAndGenerateInterest();
    expect(await count(), before);
  });

  group('turning interest off', () {
    late AppDatabase db;
    late InterestService service;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      service = InterestService(db);
      await db.insertCustomer(
        CustomersCompanion.insert(id: 'c', name: 'C', phoneNumber: ''),
      );
      final now = DateTime.now();
      await db.insertTransaction(
        TransactionsCompanion.insert(
          id: 'loan',
          customerId: 'c',
          amount: 1000,
          type: 'GAVE',
          date: Value(DateTime(now.year, now.month - 3, now.day)),
          interestRate: const Value(2),
          interestPeriod: const Value('MONTHLY'),
        ),
      );
      await service.checkAndGenerateInterest();
    });
    tearDown(() => db.close());

    Future<Transaction> loan() async => (await db.getTransactionById('loan'))!;
    Future<List<Transaction>> entries() async =>
        service.interestEntriesOf(await loan());
    Future<double> balance() async =>
        (await db.getCustomerById('c'))!.currentBalance;

    test('stop keeps every entry and the rate', () async {
      final before = (await entries()).length;
      await service.turnOffInterest(await loan(), remove: false);
      expect((await entries()).length, before);
      expect((await loan()).interestRate, 2);
      expect((await loan()).interestStoppedAt, isNotNull);
    });

    test('remove with nothing paid leaves a normal entry', () async {
      await service.turnOffInterest(await loan(), remove: true);
      expect(await entries(), isEmpty);
      expect((await loan()).interestRate, isNull);
      expect(await balance(), 1000);
    });

    test('remove never deletes paid interest', () async {
      final first = (await entries()).first;
      await db.updateTransaction(first.copyWith(isPaid: true));
      await service.turnOffInterest(await loan(), remove: true);
      expect((await entries()).single.id, first.id);
      expect((await loan()).interestStoppedAt, isNotNull);
      expect(await balance(), 1000);
    });

    test('a loan whose rate was already dropped can be repaired', () async {
      final before = (await entries()).length;
      await db.updateTransaction(
        (await loan()).copyWith(
          interestRate: const Value(null),
          interestPeriod: const Value(null),
        ),
      );
      await service.turnOffInterest(await loan(), remove: false);
      expect((await entries()).length, before);
      expect((await loan()).interestRate, 2);
      expect((await loan()).interestPeriod, 'MONTHLY');
      expect((await loan()).interestStoppedAt, isNotNull);
    });
  });
}
