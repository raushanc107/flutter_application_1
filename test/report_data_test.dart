import 'package:flutter_test/flutter_test.dart';
import 'package:khatabook/core/database/database.dart';
import 'package:khatabook/features/reports/report_data.dart';

final now = DateTime(2026, 12, 24, 10);

Customer customer(String id, {bool excluded = false}) => Customer(
  id: id,
  name: id,
  phoneNumber: '',
  currentBalance: 0,
  lastUpdated: now,
  isExcluded: excluded,
);

Transaction entry(
  String id,
  String customerId,
  double amount,
  DateTime date, {
  String type = 'GAVE',
  double? rate,
  String? parent,
  bool interest = false,
  bool paid = false,
}) => Transaction(
  id: id,
  customerId: customerId,
  amount: amount,
  type: type,
  date: date,
  interestRate: rate,
  interestPeriod: rate == null ? null : 'MONTHLY',
  parentTransactionId: parent,
  isInterestEntry: interest,
  isRecurringParent: false,
  isPaid: paid,
  isExcluded: false,
);

Report report(
  List<Transaction> transactions, {
  List<RecurringTransaction> schedules = const [],
  List<Customer>? customers,
  DateRangeType range = DateRangeType.thisYear,
}) => buildReport(
  ReportInput(
    customers: customers ?? [customer('a'), customer('b')],
    transactions: transactions,
    schedules: schedules,
    range: range,
    now: now,
  ),
);

void main() {
  test('an empty ledger gives an empty report', () {
    final r = report([], range: DateRangeType.allTime);
    expect(r.balance, 0);
    expect(r.earned, 0);
    expect(r.earnFrom, isEmpty);
    expect(r.followUps, isEmpty);
    expect(r.steps, hasLength(1));
  });

  test('the line ends on the balance, leaving out excluded customers', () {
    final r = report(
      [
        entry('1', 'a', 500, DateTime(2025, 6, 1)),
        entry('2', 'a', 300, DateTime(2026, 3, 5)),
        entry('3', 'a', 100, DateTime(2026, 4, 5), type: 'GOT'),
        entry('4', 'x', 9000, DateTime(2026, 4, 5)),
        entry('5', 'b', 50, DateTime(2027, 1, 5)),
      ],
      customers: [customer('a'), customer('b'), customer('x', excluded: true)],
    );
    expect(r.startBalance, 500);
    expect(r.balance, 750);
    expect(r.steps, hasLength(12));
    expect(r.steps.last.balance, 750);
    expect(r.steps[2].gave, 300);
    expect(r.steps[3].got, 100);
    expect(r.get.map((s) => s.customerId), ['a', 'b']);
  });

  test('money received settles the oldest first when ageing', () {
    final r = report([
      entry('1', 'a', 1000, DateTime(2026, 1, 1)),
      entry('2', 'a', 400, DateTime(2026, 12, 20)),
      entry('3', 'a', 700, DateTime(2026, 11, 1), type: 'GOT'),
    ]);
    expect(r.ages, [400, 0, 0, 300]);
    expect(r.followUps.single.days, 53);
    expect(r.followUps.single.everPaid, isTrue);
    expect(r.returned / r.lent, closeTo(.5, .001));
  });

  test('a customer with several loans and a schedule is one group', () {
    final r = report(
      [
        entry('loan1', 'a', 50000, DateTime(2026, 10, 10), rate: 2),
        entry('loan2', 'a', 20000, DateTime(2026, 10, 15), rate: 1.5),
        entry('rent', 'a', 0, DateTime(2026, 10, 1)),
        entry(
          'i1',
          'a',
          1000,
          DateTime(2026, 11, 10),
          parent: 'loan1',
          interest: true,
          paid: true,
        ),
        entry(
          'i2',
          'a',
          1000,
          DateTime(2026, 12, 10),
          parent: 'loan1',
          interest: true,
        ),
        entry(
          'i3',
          'a',
          300,
          DateTime(2026, 11, 15),
          parent: 'loan2',
          interest: true,
        ),
        entry('r1', 'a', 2000, DateTime(2026, 12, 1), parent: 'rent'),
      ],
      schedules: [
        RecurringTransaction(
          id: 's',
          customerId: 'a',
          amount: 2000,
          type: 'GAVE',
          frequency: 'MONTHLY',
          startDate: DateTime(2026, 10, 1),
          note: 'Shop rent',
          isActive: true,
          lastGeneratedDate: DateTime(2026, 12, 1),
          linkedTransactionId: 'rent',
        ),
      ],
    );
    expect(r.earned, 4300);
    expect(r.due, 3300);
    final group = r.earnFrom.single;
    expect(group.items, hasLength(3));
    expect(group.value, 4300);
    expect(group.monthly, 3300);
    expect(r.months[10].received, 1000);
    expect(r.months[10].pending, 300);
    // Charges are not money that changed hands.
    expect(r.lent, 70000);
    final first = group.items.firstWhere((i) => i.principal == 50000);
    expect(first.nextDate, DateTime(2027, 1, 10));
    expect(first.built, closeTo(451.61, .01));
  });

  test('interest on money borrowed is what the user pays', () {
    final r = report([
      entry('loan', 'b', 10000, DateTime(2026, 10, 1), type: 'GOT', rate: 2),
      entry(
        'i',
        'b',
        200,
        DateTime(2026, 11, 1),
        type: 'GOT',
        parent: 'loan',
        interest: true,
      ),
    ]);
    expect(r.earned, 0);
    expect(r.paid, 200);
    expect(r.payTo.single.customerId, 'b');
    expect(r.months[10].paid, 200);
    expect(r.give.single.amount, 10200);
  });

  test('the period picks which charges count', () {
    final entries = [
      entry('loan', 'a', 1000, DateTime(2026, 1, 1), rate: 1),
      for (var m = 2; m <= 12; m++)
        entry(
          'i$m',
          'a',
          10,
          DateTime(2026, m),
          parent: 'loan',
          interest: true,
        ),
    ];
    expect(report(entries, range: DateRangeType.thisMonth).earned, 10);
    expect(report(entries, range: DateRangeType.last3Months).earned, 30);
    expect(report(entries, range: DateRangeType.thisYear).earned, 110);
    expect(report(entries, range: DateRangeType.today).earned, 0);
    final month = report(entries, range: DateRangeType.thisMonth);
    expect(month.months.where((m) => m.inPeriod), hasLength(1));
  });
}
