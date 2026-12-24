import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatabook/core/database/database.dart';
import 'package:khatabook/core/providers/language_provider.dart';
import 'package:khatabook/features/cards/card_management_screen.dart';
import 'package:khatabook/features/reports/report_data.dart';
import 'package:khatabook/features/reports/report_view.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'report_data_test.dart' show customer, entry, now;

Future<void> show(
  WidgetTester tester,
  Widget screen, {
  AppDatabase? database,
  Brightness brightness = Brightness.light,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(320, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => LanguageProvider()),
        if (database != null) Provider<AppDatabase>.value(value: database),
      ],
      child: MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: screen,
      ),
    ),
  );
  await tester.pump();
}

Report sample({bool empty = false}) => buildReport(
  ReportInput(
    customers: [for (var i = 0; i < 6; i++) customer('person $i')],
    transactions: empty
        ? []
        : [
            for (var i = 0; i < 6; i++)
              entry('g$i', 'person $i', 1000000.0 - i, DateTime(2026, 1, 5)),
            entry('loan', 'person 0', 50000, DateTime(2026, 2, 1), rate: 2),
            entry('loan2', 'person 0', 20000, DateTime(2026, 3, 1), rate: 1.5),
            entry(
              'i1',
              'person 0',
              1000,
              DateTime(2026, 4, 1),
              parent: 'loan',
              interest: true,
            ),
            entry(
              'i2',
              'person 0',
              300,
              DateTime(2026, 4, 1),
              parent: 'loan2',
              interest: true,
            ),
          ],
    schedules: const [],
    range: DateRangeType.thisYear,
    now: now,
  ),
);

Widget view(Report report, [ValueChanged<String>? onOpen]) => Scaffold(
  body: SingleChildScrollView(
    child: ReportView(
      report: report,
      period: 'This year',
      onPeriod: () {},
      onOpenCustomer: onOpen ?? (_) {},
    ),
  ),
);

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('the report fits a narrow ${brightness.name} screen', (
      tester,
    ) async {
      await show(tester, view(sample()), brightness: brightness);
      expect(find.text('You earn from'), findsOneWidget);
      expect(find.text('Follow up, today'), findsOneWidget);
      expect(find.text('Others'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('an empty report says so', (tester) async {
    await show(tester, view(sample(empty: true)));
    expect(find.text('Nothing earned in this period.'), findsOneWidget);
    expect(find.text('No one owes you right now.'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a customer with two loans opens to show each', (tester) async {
    String? opened;
    await show(tester, view(sample(), (id) => opened = id));
    expect(find.text('₹10,00,000'), findsNothing);
    final row = find.byKey(const ValueKey('who-in-person 0'));
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('₹50,000 · 2% a month'), findsOneWidget);
    expect(find.text('₹20,000 · 1.5% a month'), findsOneWidget);
    final link = find.byKey(const ValueKey('open-person 0'));
    await tester.ensureVisible(link);
    await tester.tap(link);
    expect(opened, 'person 0');
  });

  testWidgets('cards are shown one at a time with their actions', (
    tester,
  ) async {
    final database = AppDatabase(NativeDatabase.memory());
    await tester.runAsync(() async {
      for (final (id, type) in [('one', 'CREDIT'), ('two', 'DEBIT')]) {
        await database.saveCard(
          SavedCardsCompanion(
            id: Value(id),
            name: Value('Card $id'),
            issuer: const Value('Bank'),
            cardType: Value(type),
            network: const Value('visa'),
            cardNumber: const Value('4111111111111111'),
            expiry: const Value('01/20'),
            holderName: const Value('Someone'),
          ),
        );
      }
    });
    await show(tester, const CardManagementScreen(), database: database);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.text('All · 2'), findsOneWidget);
    expect(find.text('This card has expired'), findsOneWidget);
    expect(find.text('Default card'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('card-show')));
    await tester.pump();
    expect(find.text('4111 1111 1111 1111'), findsOneWidget);
    expect(find.text('Hide'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('card-type-DEBIT')));
    await tester.pumpAndSettle();
    expect(find.text('4111 1111 1111 1111'), findsNothing);
    expect(find.text('Set as default'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(database.close);
  });
}
