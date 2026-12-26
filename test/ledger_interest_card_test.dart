import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatabook/core/database/database.dart';
import 'package:khatabook/core/providers/language_provider.dart';
import 'package:khatabook/features/ledger/ledger_model.dart';
import 'package:khatabook/features/ledger/ledger_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const customerId = 'ledger-customer';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase database;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    database = AppDatabase(NativeDatabase.memory());
    await database.insertCustomer(
      const CustomersCompanion(
        id: Value(customerId),
        name: Value('Ashish'),
        phoneNumber: Value(''),
      ),
    );
  });

  tearDown(() async {
    await database.close();
  });

  Future<void> add(
    String id,
    double amount,
    DateTime date, {
    String type = 'GAVE',
    String? parent,
    double? rate,
    bool interestEntry = false,
    bool paid = false,
    bool recurringParent = false,
    String? note,
    DateTime? calculated,
  }) => database.insertTransaction(
    TransactionsCompanion(
      id: Value(id),
      customerId: const Value(customerId),
      amount: Value(amount),
      type: Value(type),
      date: Value(date),
      notes: Value(note ?? id),
      parentTransactionId: Value(parent),
      interestRate: Value(rate),
      interestPeriod: Value(rate == null ? null : 'MONTHLY'),
      lastInterestCalculatedDate: Value(calculated),
      isInterestEntry: Value(interestEntry),
      isPaid: Value(paid),
      isRecurringParent: Value(recurringParent),
    ),
  );

  /// A plain entry, a loan with one paid and one pending month, then money back.
  Future<void> addLoan() async {
    final now = DateTime.now();
    await add('udhaar', 8000, DateTime(now.year, now.month - 6, 14));
    final loanDate = DateTime(now.year, now.month - 3, 1, 9);
    final charged = DateTime(now.year, now.month, 1);
    await add('loan', 50000, loanDate, rate: 2, calculated: charged);
    await add(
      'paid-month',
      1000,
      DateTime(now.year, now.month - 1, 1),
      parent: 'loan',
      interestEntry: true,
      paid: true,
    );
    await add(
      'due-month',
      1000,
      charged,
      parent: 'loan',
      interestEntry: true,
      note: 'Interest (2.0% Monthly) for October ${now.year}',
    );
    await add('return', 40000, now, type: 'GOT');
  }

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final customer = await database.getCustomerById(customerId);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AppDatabase>.value(value: database),
          ChangeNotifierProvider(create: (_) => LanguageProvider()),
        ],
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: LedgerScreen(customer: customer!),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }

  Finder byKey(String key) => find.byKey(ValueKey(key));

  String textOf(WidgetTester tester, String key) =>
      tester.widget<Text>(byKey(key)).data!;

  testWidgets('one row per loan, and balances end at the total', (
    tester,
  ) async {
    await addLoan();
    await open(tester);

    expect(textOf(tester, 'ledger-total'), '₹19,000');
    expect(textOf(tester, 'ledger-balance-return'), 'Bal ₹19,000');
    expect(textOf(tester, 'ledger-balance-loan'), 'Bal ₹59,000');
    expect(textOf(tester, 'ledger-balance-udhaar'), 'Bal ₹8,000');
    // Charges are inside the loan, not rows of their own.
    expect(byKey('ledger-row-due-month'), findsNothing);
    expect(byKey('ledger-row-paid-month'), findsNothing);
    expect(find.textContaining('2% monthly · next '), findsOneWidget);
    expect(find.text('₹1,000 pending'), findsOneWidget);
    expect(find.textContaining('interest pending'), findsOneWidget);
    await close(tester);
  });

  testWidgets('loan details show one upcoming line and mark a month paid', (
    tester,
  ) async {
    await addLoan();
    await open(tester);

    await tester.tap(byKey('ledger-row-loan'));
    await tester.pumpAndSettle();

    expect(byKey('sheet-upcoming'), findsOneWidget);
    expect(find.textContaining(' / ₹1,000'), findsOneWidget);
    expect(find.text('till today'), findsOneWidget);
    expect(find.text('Pending · ₹1,000'), findsOneWidget);
    expect(find.text('Paid history · ₹1,000'), findsOneWidget);
    expect(find.text('Interest for October'), findsOneWidget);
    expect(find.text('You gave'), findsOneWidget);

    await tester.tap(byKey('mark-paid-due-month'));
    await tester.pumpAndSettle();

    expect((await database.getTransactionById('due-month'))!.isPaid, isTrue);
    expect(find.text('Paid history · ₹2,000'), findsOneWidget);
    expect(find.textContaining('Pending ·'), findsNothing);
    expect(textOf(tester, 'ledger-total'), '₹18,000');
    await close(tester);
  });

  testWidgets('filter hides rows without changing balances', (tester) async {
    await addLoan();
    await open(tester);

    Future<void> choose(String name) async {
      await tester.tap(byKey('ledger-filter'));
      await tester.pumpAndSettle();
      await tester.tap(byKey('ledger-filter-$name'));
      await tester.pumpAndSettle();
    }

    await choose('normal');
    expect(byKey('ledger-row-loan'), findsNothing);
    expect(textOf(tester, 'ledger-balance-return'), 'Bal ₹19,000');

    await choose('advance');
    expect(byKey('ledger-row-return'), findsNothing);
    expect(textOf(tester, 'ledger-balance-loan'), 'Bal ₹59,000');
    await close(tester);
  });

  testWidgets('entry and balance sheets', (tester) async {
    await addLoan();
    await open(tester);

    await tester.tap(byKey('ledger-row-return'));
    await tester.pumpAndSettle();
    expect(find.text('You got'), findsOneWidget);
    expect(find.text('Balance after'), findsOneWidget);
    await tester.tap(byKey('sheet-paid'));
    await tester.pumpAndSettle();
    expect((await database.getTransactionById('return'))!.isPaid, isTrue);
    expect(find.text('Mark unpaid'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(byKey('ledger-hero'));
    await tester.pumpAndSettle();
    expect(find.text('Total to get ₹59,000'), findsOneWidget);
    expect(find.text('Loans and entries'), findsOneWidget);
    await tester.tap(byKey('summary-item-loan'));
    await tester.pumpAndSettle();
    expect(byKey('sheet-upcoming'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the balance moves into the top bar on scroll', (tester) async {
    final now = DateTime.now();
    for (var i = 0; i < 20; i++) {
      await add('entry-$i', 100, now.subtract(Duration(days: i)));
    }
    await open(tester);

    double heroOpacity() => tester
        .widget<AnimatedOpacity>(
          find.ancestor(
            of: byKey('ledger-hero'),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;

    expect(heroOpacity(), 1);
    await tester.drag(find.byType(ListView), const Offset(0, -130));
    await tester.pumpAndSettle();
    expect(heroOpacity(), 0);
    await close(tester);
  });

  testWidgets('a new customer sees only the add buttons', (tester) async {
    await open(tester);

    expect(find.text('No entries yet'), findsOneWidget);
    expect(byKey('ledger-hero'), findsNothing);
    expect(byKey('ledger-filter'), findsNothing);
    expect(byKey('ledger-export'), findsNothing);
    expect(byKey('ledger-remind'), findsNothing);
    expect(find.text('− You gave'), findsOneWidget);
    expect(find.text('+ You got'), findsOneWidget);
    await close(tester);
  });

  test('a stopped recurring payment keeps its pending charges', () {
    Transaction tx(String id, double amount, {String? parent}) => Transaction(
      id: id,
      customerId: customerId,
      amount: amount,
      type: 'GAVE',
      date: DateTime(2026, 1, parent == null ? 1 : 2),
      isRecurringParent: parent == null,
      parentTransactionId: parent,
      isPaid: false,
      isExcluded: false,
    );
    final data = LedgerData.build(
      [tx('r1', 500, parent: 'rent'), tx('rent', 0)],
      [
        RecurringTransaction(
          id: 's',
          customerId: customerId,
          amount: 500,
          type: 'GAVE',
          frequency: 'MONTHLY',
          startDate: DateTime(2026, 1, 1),
          note: 'Rent',
          isActive: false,
          linkedTransactionId: 'rent',
        ),
      ],
    );

    final item = data.rows.single.item!;
    expect(item.stopped, isTrue);
    expect(Upcoming.of(item), isNull);
    expect(data.total, 500);
    expect(chargeKind([item]), 'recurring');
    expect(chargeKind([]), 'interest');
  });
}
