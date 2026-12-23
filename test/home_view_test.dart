import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatabook/core/database/database.dart';
import 'package:khatabook/core/localization/translations.dart';
import 'package:khatabook/features/dashboard/home_icons.dart';
import 'package:khatabook/features/dashboard/home_view.dart';

Customer customer(String name, double balance, {bool excluded = false}) =>
    Customer(
      id: name,
      name: name,
      phoneNumber: '',
      currentBalance: balance,
      lastUpdated: DateTime(2026, 12, 13),
      isExcluded: excluded,
    );

String t(String key, [Map<String, String> values = const {}]) {
  var text = AppTranslations.get('en', key);
  for (final entry in values.entries) {
    text = text.replaceAll('{${entry.key}}', entry.value);
  }
  return text;
}

Future<void> pump(WidgetTester tester, List<Customer> customers) async {
  tester.view.physicalSize = const Size(390, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: HomeView(
        customers: customers,
        alerts: const {'Ashish': CustomerAlerts(overdue: 2)},
        t: t,
        onSettings: () {},
        onAdd: () {},
        onOpen: (_) {},
        onOptions: (_) {},
      ),
    ),
  );
}

final sample = [
  customer('Ravi', 0),
  customer('Ashish', 60000),
  customer('Ketan', 135000),
  customer('Khushi', 442, excluded: true),
  customer('Meena', -500),
];

double top(WidgetTester tester, String name) =>
    tester.getTopLeft(find.byKey(ValueKey('home-row-$name'))).dy;

void main() {
  test('every icon path can be drawn', () {
    for (final path in [
      HomeIcons.logo,
      HomeIcons.settings,
      HomeIcons.search,
      HomeIcons.filter,
      HomeIcons.addUser,
      HomeIcons.next,
      HomeIcons.down,
    ]) {
      final bounds = svgPath(path).getBounds();
      expect(bounds.left >= 0 && bounds.right <= 24, isTrue, reason: path);
      expect(bounds.top >= 0 && bounds.bottom <= 24, isTrue, reason: path);
    }
  });

  testWidgets('net balance leaves out excluded; settled customers come last', (
    tester,
  ) async {
    await pump(tester, sample);

    expect(find.text('₹1,94,500'), findsOneWidget);
    expect(find.text('5 customers'), findsOneWidget);
    expect(top(tester, 'Ketan'), lessThan(top(tester, 'Ashish')));
    expect(top(tester, 'Meena'), lessThan(top(tester, 'Khushi')));
    expect(top(tester, 'Khushi'), lessThan(top(tester, 'Ravi')));
  });

  testWidgets('attention pill, search and filter narrow the list', (
    tester,
  ) async {
    await pump(tester, sample);

    await tester.tap(find.byKey(const ValueKey('home-alert')));
    await tester.pump();
    expect(find.text('1 need attention'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('home-alert')));
    await tester.pump();

    await tester.enterText(find.byKey(const ValueKey('home-search')), 'zz');
    await tester.pump();
    expect(find.text('No results found'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('home-search')), '');
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('home-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-option-give')));
    await tester.pumpAndSettle();
    expect(find.text('1 customer'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-row-Meena')), findsOneWidget);
  });

  testWidgets('the balance moves into the top bar on scroll', (tester) async {
    await pump(tester, [for (var i = 0; i < 20; i++) customer('C$i', 100)]);
    expect(find.byKey(const ValueKey('home-mini-balance')), findsOneWidget);
    final title = tester.getSize(
      find.byKey(const ValueKey('home-mini-balance')),
    );
    expect(title.height, 0);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const ValueKey('home-mini-balance'))).height,
      greaterThan(0),
    );
    expect(find.byKey(const ValueKey('home-search')), findsOneWidget);
  });

  testWidgets('first run shows only the welcome and the add button', (
    tester,
  ) async {
    await pump(tester, []);

    expect(find.text('No customers yet'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-add')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-search')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
