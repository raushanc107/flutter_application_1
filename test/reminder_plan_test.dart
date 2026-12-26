import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatabook/core/database/database.dart';
import 'package:khatabook/core/services/reminders/reminder_plan.dart';
import 'package:khatabook/core/services/reminders/reminder_text.dart';

import 'report_data_test.dart' show customer, entry;

final now = DateTime(2026, 12, 24, 10);

List<Reminder> plan(
  List<Transaction> transactions, {
  List<RecurringTransaction> schedules = const [],
  List<Customer>? customers,
  DateTime? at,
}) => planReminders(
  customers: customers ?? [customer('a'), customer('b')],
  transactions: transactions,
  schedules: schedules,
  now: at ?? now,
  minutes: 9 * 60,
);

void main() {
  test('a loan is reminded of on the day and three days after', () {
    final r = plan([
      entry('loan', 'a', 50000, DateTime(2026, 4, 10), rate: 2),
      for (var m = 5; m <= 12; m++)
        entry(
          'i$m',
          'a',
          1000,
          DateTime(2026, m, 10),
          parent: 'loan',
          interest: true,
          paid: true,
        ),
    ]);
    expect(r[0].at, DateTime(2027, 1, 10, 9));
    expect(r[1].at, DateTime(2027, 1, 13, 9));
    expect(r[1].followUp, isTrue);
    expect(reminderText(r[0], 'en').title, 'Collect ₹1,000 from a');
    expect(reminderText(r[0], 'en').body, 'Interest on ₹50,000 is due today.');
    expect(reminderText(r[1], 'en').title, '₹1,000 from a is still pending');
    expect(reminderText(r[1], 'en').body, 'Interest was due on 10 January.');
  });

  test('an unpaid charge is followed up until it is paid', () {
    Transaction charge(bool paid) => entry(
      'i',
      'a',
      200,
      DateTime(2026, 12, 23),
      type: 'GOT',
      parent: 'loan',
      interest: true,
      paid: paid,
    );
    final unpaid = plan([charge(false)]);
    expect(unpaid.single.at, DateTime(2026, 12, 26, 9));
    expect(
      reminderText(unpaid.single, 'en').title,
      '₹200 to a is still pending',
    );
    expect(plan([charge(true)]), isEmpty);
  });

  test('several on one day make one notification with both totals', () {
    final r = plan([
      entry('one', 'a', 50000, DateTime(2026, 12, 1), rate: 2),
      entry('two', 'b', 10000, DateTime(2026, 12, 1), rate: 2, type: 'GOT'),
    ]);
    final first = r.first;
    expect(first.charges, hasLength(2));
    expect(first.customerId, isNull);
    expect(reminderText(first, 'en').title, '2 payments due today');
    expect(
      reminderText(first, 'en').body,
      '₹1,000 to collect · ₹200 to pay\na, b',
    );
  });

  test('stopped, excluded and finished things are left out', () {
    final stopped = entry(
      'loan',
      'a',
      1000,
      DateTime(2026, 12, 1),
      rate: 2,
    ).copyWith(interestStoppedAt: Value(DateTime(2026, 12, 2)));
    expect(plan([stopped]), isEmpty);
    expect(
      plan(
        [entry('loan', 'x', 1000, DateTime(2026, 12, 1), rate: 2)],
        customers: [customer('x', excluded: true)],
      ),
      isEmpty,
    );
  });

  test('a daily payment stays within what an iPhone holds', () {
    final r = plan(
      [],
      schedules: [
        RecurringTransaction(
          id: 's',
          customerId: 'a',
          amount: 10,
          type: 'GAVE',
          frequency: 'DAILY',
          startDate: DateTime(2026, 12, 1),
          note: 'Milk',
          isActive: true,
          lastGeneratedDate: DateTime(2026, 12, 24),
        ),
      ],
    );
    expect(r, hasLength(maxReminders));
    expect(r.first.at, DateTime(2026, 12, 25, 9));
    expect(reminderText(r.first, 'hi').title, isNotEmpty);
    expect(reminderText(r.first, 'hinglish').body, 'Milk aaj due hai.');
  });
}
