import 'package:flutter_test/flutter_test.dart';
import 'package:khatabook/core/database/database.dart';
import 'package:khatabook/core/services/widgets/widget_data.dart';

final now = DateTime(2026, 12, 24, 10);

Customer customer(String id, double balance, {bool excluded = false}) =>
    Customer(
      id: id,
      name: id,
      phoneNumber: '',
      currentBalance: balance,
      lastUpdated: now,
      isExcluded: excluded,
    );

Transaction entry(
  String id,
  String who,
  double amount,
  DateTime date, {
  String type = 'GAVE',
  double? rate,
  String? parent,
  bool interest = false,
}) => Transaction(
  id: id,
  customerId: who,
  amount: amount,
  type: type,
  date: date,
  interestRate: rate,
  interestPeriod: rate == null ? null : 'MONTHLY',
  interestType: rate == null ? null : 'SIMPLE',
  parentTransactionId: parent,
  isInterestEntry: interest,
  isRecurringParent: false,
  isPaid: false,
  isExcluded: false,
);

Map<String, Object?> day(Map<String, Object> data, int i) =>
    (data['days'] as List)[i] as Map<String, Object?>;

void main() {
  Map<String, Object> build({
    List<Customer> customers = const [],
    List<Transaction> transactions = const [],
    bool hidden = false,
    String lang = 'en',
  }) => widgetData(
    customers: customers,
    transactions: transactions,
    schedules: const [],
    now: now,
    hidden: hidden,
    lang: lang,
  );

  final people = [customer('Ashish', 10200), customer('Ketan', -500)];
  final entries = [
    entry('loan', 'Ashish', 10000, DateTime(2026, 11, 21), rate: 2),
    entry(
      'i1',
      'Ashish',
      200,
      DateTime(2026, 12, 21),
      parent: 'loan',
      interest: true,
    ),
  ];

  test('totals, what is due and what comes next', () {
    final today = day(
      build(customers: people, transactions: entries),
      0,
    );
    expect(today['get'], '₹10,200');
    expect(today['give'], '₹500');
    expect(today['net'], '₹9,700');
    expect(today['count'], 1);
    expect((today['due'] as List).single['sub'], 'Interest · 3 days overdue');
    expect((today['next'] as List).single['sub'], 'Interest · 21 Jan');
  });

  test('a later day counts the charge that will have been added', () {
    final data = build(customers: people, transactions: entries);
    final dueDay = day(data, 28); // 21 January
    expect(dueDay['day'], '2027-01-21');
    expect(dueDay['count'], 2);
    expect(dueDay['get'], '₹10,400');
  });

  test('interest of the month builds up day by day', () {
    final data = build(
      customers: people,
      transactions: [
        entry('loan', 'Ashish', 10000, DateTime(2026, 11, 30), rate: 3.1),
      ],
    );
    // 30 November to 30 December is 30 days, 24 of them gone.
    expect(day(data, 0)['earned'], '₹248');
    expect(day(data, 0)['progress'], 80);
    expect(day(data, 6)['earned'], '₹310');
  });

  test('hidden amounts leave names and counts', () {
    final today = day(
      build(customers: people, transactions: entries, hidden: true),
      0,
    );
    expect(today['get'], hiddenAmount);
    expect((today['due'] as List).single['amount'], hiddenAmount);
    expect((today['due'] as List).single['name'], 'Ashish');
    expect(today.values.join(), isNot(contains('10,200')));
  });

  test('an empty ledger and the other languages', () {
    for (final lang in ['en', 'hi', 'hinglish']) {
      final today = day(build(lang: lang), 0);
      expect(today['count'], 0);
      expect(today['netSign'], 0);
      expect(today['lockLine'], isNotEmpty);
    }
  });

  test('excluded customers are left out', () {
    final today = day(
      build(
        customers: [customer('Ashish', 10200, excluded: true)],
        transactions: entries,
      ),
      0,
    );
    expect(today['get'], '₹0');
    expect(today['count'], 0);
  });
}
