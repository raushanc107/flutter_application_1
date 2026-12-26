import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatabook/core/database/database.dart';
import 'package:khatabook/core/providers/language_provider.dart';
import 'package:khatabook/core/services/accrual.dart';
import 'package:khatabook/features/ledger/payment_sheet.dart';
import 'package:khatabook/core/localization/translations.dart';
import 'package:khatabook/core/services/backup_service.dart';
import 'package:khatabook/core/services/due_charges.dart';
import 'package:khatabook/core/services/payment_service.dart';
import 'package:khatabook/features/ledger/ledger_model.dart';
import 'package:khatabook/features/ledger/ledger_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const customerId = 'c1';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  final now = DateTime.now();

  Future<void> addCustomer() => db.insertCustomer(
    const CustomersCompanion(
      id: Value(customerId),
      name: Value('Ravi'),
      phoneNumber: Value(''),
    ),
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    await addCustomer();
  });

  tearDown(() => db.close());

  Future<void> add(
    String id,
    double amount,
    DateTime date, {
    String type = 'GAVE',
    double? rate,
  }) => db.insertTransaction(
    TransactionsCompanion(
      id: Value(id),
      customerId: const Value(customerId),
      amount: Value(amount),
      type: Value(type),
      date: Value(date),
      notes: Value(id),
      interestRate: Value(rate),
      interestPeriod: Value(rate == null ? null : 'MONTHLY'),
    ),
  );

  Future<Transaction> entry(String id) async =>
      (await db.getTransactionById(id))!;

  Future<double> balance() async {
    await db.recalculateAllBalances();
    return (await db.getCustomerById(customerId))!.currentBalance;
  }

  Future<List<double>> rowBalances() async {
    final all = await db.watchTransactionsForCustomer(customerId).first;
    final data = LedgerData.build(all, const [], await db.getAllPayments());
    return [for (final row in data.rows.reversed) row.balance];
  }

  test('a part payment lowers that row and every newer one', () async {
    await add('a', 1000, DateTime(2026, 1, 1));
    await add('b', 500, DateTime(2026, 2, 1));
    await add('c', 200, DateTime(2026, 3, 1));
    expect(await rowBalances(), [1000, 1500, 1700]);

    await PaymentService(db).record(entryId: 'b', amount: 400, paidAt: now);

    expect(await rowBalances(), [1000, 1100, 1300]);
    expect(await balance(), 1300);
    expect((await entry('b')).due, 100);
    expect((await entry('b')).isPaid, false);
  });

  test('mark paid takes only what is left, and unpaid gives it back', () async {
    await add('a', 1000, DateTime(2026, 1, 1));
    final service = PaymentService(db);
    await service.record(entryId: 'a', amount: 400, paidAt: now);
    await service.setPaid(await entry('a'), true);

    expect([for (final p in await db.getAllPayments()) p.amount], [400, 600]);
    expect((await entry('a')).isPaid, true);
    expect(await balance(), 0);

    await service.setPaid(await entry('a'), false);
    expect(await db.getAllPayments(), isEmpty);
    expect(await balance(), 1000);
  });

  test('more than what is owed is refused', () async {
    await add('a', 1000, DateTime(2026, 1, 1));
    await expectLater(
      PaymentService(db).record(entryId: 'a', amount: 1001, paidAt: now),
      throwsArgumentError,
    );
    expect(await db.getAllPayments(), isEmpty);
    expect(await balance(), 1000);
  });

  test('an amount edited above what was paid is owed again', () async {
    await add('a', 1000, DateTime(2026, 1, 1));
    await PaymentService(db).record(entryId: 'a', amount: 1000, paidAt: now);
    await db.updateTransaction((await entry('a')).copyWith(amount: 1200));
    expect((await entry('a')).due, 200);
    expect(await balance(), 200);
  });

  group('a loan', () {
    final first = DateTime(now.year, now.month - 2, 1);
    final paidOn = DateTime(now.year, now.month - 1, 16);
    final periodDays = DateTime.utc(
      now.year,
      now.month,
      1,
    ).difference(DateTime.utc(now.year, now.month - 1, 1)).inDays;
    final corrected =
        ((200 * 15 + 124 * (periodDays - 15)) / periodDays * 100).round() / 100;

    Future<List<double>> charges() async => [
      for (final t in await db.getTransactionsForCustomer(customerId))
        if (t.isInterestEntry ?? false) t.amount,
    ];

    setUp(() async {
      await add('loan', 10000, first, rate: 2);
      await addDueCharges(db);
      expect(await charges(), [200, 200]);
    });

    test(
      'interest first, then principal, with the later month redone',
      () async {
        await PaymentService(
          db,
        ).record(entryId: 'loan', amount: 4000, paidAt: paidOn);

        expect((await entry('loan')).due, 6200);
        expect(await charges(), [200, corrected]);
        expect(await balance(), closeTo(6200 + corrected, 0.001));
        // Running it again adds nothing.
        await addDueCharges(db);
        expect(await charges(), [200, corrected]);
      },
    );

    test('taking the payment back restores every figure', () async {
      final service = PaymentService(db);
      await service.record(entryId: 'loan', amount: 4000, paidAt: paidOn);
      await service.remove((await db.getAllPayments()).first.groupId);

      expect((await entry('loan')).due, 10000);
      expect(await charges(), [200, 200]);
      expect(await db.getAllPayments(), isEmpty);
      expect(await balance(), 10400);
    });

    test('principal only leaves the interest owing', () async {
      await PaymentService(db).record(
        entryId: 'loan',
        amount: 4000,
        paidAt: now,
        interestFirst: false,
      );
      expect((await entry('loan')).due, 6000);
      expect(await charges(), [200, 200]);
      expect(await balance(), 6400);
    });

    test('fully repaid at the start is charged nothing more', () async {
      await PaymentService(db).record(
        entryId: 'loan',
        amount: 10000,
        paidAt: first,
        interestFirst: false,
      );
      expect((await entry('loan')).isPaid, true);
      expect(await charges(), [0, 0]);
      await addDueCharges(db);
      expect(await charges(), [0, 0]);
      expect(await balance(), 0);
    });
  });

  test('a repaid loan can still be stopped with the days it was out', () async {
    await add(
      'loan',
      10000,
      DateTime(now.year, now.month - 1, now.day),
      rate: 2,
    );
    await addDueCharges(db);
    final paidAt = DateTime.now();
    await PaymentService(db).record(
      entryId: 'loan',
      amount: 10000,
      paidAt: paidAt,
      interestFirst: false,
    );
    final loan = await entry('loan');
    final entries = await db.getTransactionsForCustomer(customerId);
    final part = interestAccrual(
      loan,
      entries,
      now: DateTime.now().add(const Duration(days: 3)),
      payments: await db.getAllPayments(),
    );
    // Nothing is charged for days after the money came back.
    final sameDay = interestAccrual(
      loan,
      entries,
      payments: await db.getAllPayments(),
    );
    expect(part?.amount, sameDay?.amount);
  });

  group('paying a loan off', () {
    // Charged twice, the last time five days ago.
    final start = DateTime(now.year, now.month - 2, now.day - 5);
    late double tail;
    late double dues;

    Future<PaymentPlan> plan(double amount, {DateTime? at}) async =>
        planPayment(
          entry: await entry('loan'),
          entries: await db.getTransactionsForCustomer(customerId),
          payments: await db.getAllPayments(),
          amount: amount,
          paidAt: at ?? DateTime.now(),
        );

    Future<void> payOff(double amount, {bool waive = false}) async {
      await PaymentService(db).record(
        entryId: 'loan',
        amount: amount,
        paidAt: DateTime.now(),
        waive: waive,
      );
    }

    Future<Iterable<Transaction>> closing() async =>
        (await db.getAllTransactions()).where(
          (t) => t.id.startsWith(closingPrefix),
        );

    setUp(() async {
      await add('loan', 10000, start, rate: 2);
      await addDueCharges(db);
      dues = await balance() - 10000;
      tail = (await plan(1e9)).closingInterest;
      expect(tail, greaterThan(0));
    });

    test('"all" includes the interest up to today', () async {
      expect((await plan(0)).limit, closeTo(10000 + dues + tail, 0.001));
      expect((await plan(5000)).closingInterest, 0);
    });

    test('paying it all leaves nothing, now or later', () async {
      await payOff(10000 + dues + tail);
      expect(await balance(), closeTo(0, 0.001));
      await addDueCharges(db);
      expect(await balance(), closeTo(0, 0.001));
      expect((await closing()).single.isPaid, isTrue);
    });

    test(
      'paying only the principal and dues leaves those days owing',
      () async {
        await payOff(10000 + dues);
        expect((await entry('loan')).due, 0);
        expect(await balance(), closeTo(tail, 0.001));
      },
    );

    test('waived days are never charged', () async {
      await payOff(10000 + dues, waive: true);
      await addDueCharges(db);
      expect(await balance(), closeTo(0, 0.001));
      expect((await closing()).single.amount, 0);
      expect(
        (await db.getAllAuditEvents()).map((e) => e.kind),
        contains('waived'),
      );
    });

    test('removing the payment takes the extra charge with it', () async {
      final before = await balance();
      await payOff(10000 + dues + tail);
      await PaymentService(
        db,
      ).remove((await db.getAllPayments()).first.groupId);
      expect(await closing(), isEmpty);
      expect((await entry('loan')).due, 10000);
      expect(await balance(), closeTo(before, 0.001));
    });

    test('a backdated payoff settles the charge already added', () async {
      // The day before the last charge, which covered days after repayment.
      final at = DateTime(now.year, now.month, now.day - 6, 12);
      final all = (await plan(0, at: at)).limit;
      await PaymentService(db).record(entryId: 'loan', amount: all, paidAt: at);
      await addDueCharges(db);
      expect(await balance(), closeTo(0, 0.001));
      expect(await closing(), isEmpty);
    });
  });

  test('history keeps what changed and what was deleted', () async {
    await add('a', 700, DateTime(2026, 1, 1));
    await db.updateTransaction((await entry('a')).copyWith(amount: 750));
    await PaymentService(db).record(entryId: 'a', amount: 50, paidAt: now);
    await db.deleteTransactionWithChildren(await entry('a'));

    final history = await db.watchHistory(customerId).first;
    expect(
      [for (final e in history) e.kind],
      ['deleted', 'payment', 'amount', 'added'],
    );
    expect(jsonDecode(history[2].data), containsPair('from', 700));
    expect(await db.getAllPayments(), isEmpty);
  });

  test('a backup carries payments and history', () async {
    await add('a', 1000, DateTime(2026, 1, 1));
    await PaymentService(db).record(entryId: 'a', amount: 400, paidAt: now);
    final json = await BackupService(db).createBackupJson();
    final lines = (await db.getAllAuditEvents()).length;

    await BackupService(db).restoreFromJsonString(json);

    expect((await entry('a')).due, 600);
    expect((await db.getAllPayments()).single.amount, 400);
    expect((await db.getAllAuditEvents()).length, lines);
    expect(await balance(), 600);

    // Importing the same file again changes nothing.
    await BackupService(db).importFromJsonString(json);
    expect((await db.getAllPayments()).length, 1);
    expect((await db.getAllAuditEvents()).length, lines);
  });

  test('a backup from before payments still restores', () async {
    await add('a', 1000, DateTime(2026, 1, 1));
    await add('b', 300, DateTime(2026, 1, 2));
    await db.updateTransaction((await entry('b')).copyWith(isPaid: true));
    final data =
        jsonDecode(await BackupService(db).createBackupJson())
              as Map<String, dynamic>
          ..remove('payments')
          ..remove('history');
    for (final t in data['transactions'] as List) {
      (t as Map).remove('paidAmount');
    }

    await BackupService(db).restoreFromJsonString(jsonEncode(data));

    expect(await balance(), 1000);
    expect((await entry('b')).isPaid, true);
    expect(await db.getAllAuditEvents(), isEmpty);
  });

  test('the database from the released app upgrades untouched', () async {
    final file = File(
      '${Directory.systemTemp.createTempSync().path}/old.sqlite',
    );
    final schema = File('test/fixtures/schema_v9.sql').readAsStringSync();
    final old = AppDatabase(
      NativeDatabase(
        file,
        setup: (raw) {
          if (raw.select('PRAGMA user_version').first.values.first == 0) {
            raw.execute(schema);
            raw.execute(
              "insert into customers (id, name, phone_number, "
              "current_balance) values ('c1', 'Ravi', '', 1000)",
            );
            raw.execute(
              "insert into transactions (id, customer_id, amount, type, "
              "is_paid) values ('a', 'c1', 1000, 'GAVE', 0), "
              "('b', 'c1', 300, 'GAVE', 1)",
            );
            raw.execute('PRAGMA user_version = 9');
          }
        },
      ),
    );
    await db.close();
    db = old;

    expect((await db.getAllTransactions()).length, 2);
    expect((await entry('a')).paidAmount, isNull);
    expect((await entry('b')).due, 0);
    expect(await balance(), 1000);
    await PaymentService(db).record(entryId: 'a', amount: 250, paidAt: now);
    expect(await balance(), 750);
  });

  /// Lets database work queued outside the test's clock finish.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('paying a loan off offers to waive the last days', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final loan = Transaction(
      id: 'loan',
      customerId: customerId,
      amount: 10000,
      type: 'GAVE',
      date: DateTime.now().subtract(const Duration(days: 6)),
      interestRate: 2,
      interestPeriod: 'MONTHLY',
      isPaid: false,
      isRecurringParent: false,
      isExcluded: false,
    );
    final plan = planPayment(
      entry: loan,
      entries: [loan],
      payments: const [],
      amount: 1e9,
      paidAt: DateTime.now(),
    );
    PaymentDraft? saved;
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => LanguageProvider(),
        child: MaterialApp(
          home: Scaffold(
            body: PaymentSheet(
              entry: loan,
              entries: [loan],
              payments: const [],
              t: (key, [args = const {}]) {
                var text = AppTranslations.get('en', key);
                args.forEach((k, v) => text = text.replaceAll('{$k}', v));
                return text;
              },
              onSave: (draft) async => saved = draft,
            ),
          ),
        ),
      ),
    );
    final field = find.descendant(
      of: find.byKey(const ValueKey('payment-amount')),
      matching: find.byType(TextField),
    );
    String typed() => tester.widget<TextField>(field).controller!.text;

    await tester.tap(find.text('All ${rupees(plan.limit)}'));
    await tester.pumpAndSettle();
    expect(double.parse(typed()), closeTo(10000 + plan.closingInterest, 0.01));

    final waive = find.byKey(const ValueKey('payment-waive'));
    await tester.ensureVisible(waive);
    await tester.tap(waive);
    await tester.pumpAndSettle();
    expect(typed(), '10000');

    await tester.tap(find.byKey(const ValueKey('payment-save')));
    await tester.pumpAndSettle();
    expect(saved!.waive, isTrue);
    expect(saved!.amount, 10000);
  });

  testWidgets('a part payment shows on the entry', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await add('Groceries', 1000, DateTime(2026, 1, 4));
    await db.recalculateAllBalances();
    final customer = (await db.getCustomerById(customerId))!;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AppDatabase>.value(value: db),
          ChangeNotifierProvider(create: (_) => LanguageProvider()),
        ],
        child: MaterialApp(home: LedgerScreen(customer: customer)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ledger-row-Groceries')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sheet-part')));
    // The form opens once the ledger has been read again.
    await settle(tester);
    expect(find.byKey(const ValueKey('payment-amount')), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('payment-amount')),
        matching: find.byType(TextField),
      ),
      '400',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('payment-save')));
    await settle(tester);

    expect((await entry('Groceries')).due, 600);
    expect(find.byKey(const ValueKey('ledger-part-Groceries')), findsOneWidget);
    expect(find.text('₹600 left'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tapAt(const Offset(20, 40));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ledger-history')));
    await tester.pumpAndSettle();
    expect(find.text('Payment of ₹400'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Lets the database streams close their timers.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
