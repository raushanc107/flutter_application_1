/// What the home screen widgets show, worked out from the ledger.
///
/// A widget cannot run the app's code, so every figure and word is worked out
/// here, one set for each of the coming days, and the phone only draws them.
library;

import 'package:intl/intl.dart';

import '../../database/database.dart';
import '../../localization/translations.dart';
import '../accrual.dart';
import '../reminders/reminder_plan.dart';
import '../reminders/reminder_text.dart' show rupees;

/// Days worked out ahead, for when the app is not opened.
const widgetDays = 30;

/// How far ahead "coming up" looks.
const comingDays = 30;

const hiddenAmount = '₹ ••••';

const attentionLink = 'attention';
const customerLink = 'customer:';

Map<String, Object> widgetData({
  required List<Customer> customers,
  required List<Transaction> transactions,
  required List<RecurringTransaction> schedules,
  List<Payment> payments = const [],
  required DateTime now,
  required bool hidden,
  required String lang,
  int days = widgetDays,
}) {
  String t(String key, [Map<String, String> values = const {}]) {
    var text = AppTranslations.get(lang, key);
    for (final entry in values.entries) {
      text = text.replaceAll('{${entry.key}}', entry.value);
    }
    return text;
  }

  String money(double amount) => hidden ? hiddenAmount : rupees(amount.abs());
  DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
  String short(DateTime d) => DateFormat('d MMM').format(d);
  // Whole calendar days; UTC so a clock change cannot shorten one.
  int between(DateTime a, DateTime b) => DateTime.utc(
    b.year,
    b.month,
    b.day,
  ).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

  final today = day(now);
  final last = DateTime(today.year, today.month, today.day + days - 1);
  final charges = openCharges(
    customers: customers,
    transactions: transactions,
    schedules: schedules,
    // Anything already due has been added to the ledger.
    include: (date) => day(date).isAfter(today),
    horizon: DateTime(last.year, last.month, last.day + comingDays),
  )..sort((a, b) => a.day.compareTo(b.day));

  final included = {
    for (final c in customers)
      if (!c.isExcluded) c.id,
  };

  // Loans lent out that are still earning.
  final loans = [
    for (final loan in transactions)
      if (included.contains(loan.customerId) &&
          !loan.isExcluded &&
          loan.type == 'GAVE' &&
          (loan.interestRate ?? 0) > 0 &&
          loan.interestPeriod != null &&
          loan.interestStoppedAt == null)
        loan,
  ];

  /// Interest of the month of [date]: built up by then, and in all.
  (double, double) interest(DateTime date) {
    final from = DateTime(date.year, date.month);
    final until = DateTime(date.year, date.month + 1);
    bool inMonth(DateTime d) => !d.isBefore(from) && d.isBefore(until);

    var earned = 0.0;
    var total = 0.0;
    for (final entry in transactions) {
      if ((entry.isInterestEntry ?? false) &&
          entry.type == 'GAVE' &&
          !entry.isExcluded &&
          included.contains(entry.customerId) &&
          inMonth(entry.date)) {
        total += entry.amount;
        if (!day(entry.date).isAfter(date)) earned += entry.amount;
      }
    }
    for (final loan in loans) {
      var covered = loan.date;
      for (final d in [
        loan.lastInterestCalculatedDate,
        for (final e in transactions)
          if (e.parentTransactionId == loan.id && (e.isInterestEntry ?? false))
            e.date,
      ]) {
        if (d != null && d.isAfter(covered)) covered = d;
      }
      var previous = day(covered);
      var next = day(nextChargeDate(covered, loan.interestPeriod!));
      while (next.isBefore(until) && next.isAfter(previous)) {
        // Charges up to today are in the ledger, and so counted above.
        if (next.isAfter(today) && inMonth(next)) {
          final amount = interestBetween(
            loan,
            previous,
            next,
            payments: payments,
          );
          total += amount;
          if (!next.isAfter(date)) earned += amount;
        }
        if (next.isAfter(date)) break;
        previous = next;
        next = day(nextChargeDate(next, loan.interestPeriod!));
      }
      // The part built up of the one falling due later this month.
      if (next.isAfter(date) && inMonth(next)) {
        final length = between(previous, next);
        final gone = between(previous, date).clamp(0, length);
        if (length > 0) {
          earned += interestBetween(
            loan,
            previous,
            DateTime(previous.year, previous.month, previous.day + gone),
            periodEnd: next,
            payments: payments,
          );
        }
      }
    }
    return ((earned * 100).round() / 100, total);
  }

  Map<String, Object> snapshot(DateTime date) {
    // What will have been added by then counts like the rest.
    final balances = {
      for (final c in customers)
        if (!c.isExcluded) c.id: c.currentBalance,
    };
    for (final c in charges) {
      if (c.day.isAfter(today) && !c.day.isAfter(date)) {
        balances[c.customerId] =
            (balances[c.customerId] ?? 0) + (c.collect ? c.amount : -c.amount);
      }
    }
    var get = 0.0;
    var give = 0.0;
    for (final b in balances.values) {
      if (b > 0) {
        get += b;
      } else {
        give -= b;
      }
    }
    final net = get - give;
    final sign = net.abs() < 0.01 ? 0 : net.sign.toInt();

    final due = [
      for (final c in charges)
        if (!c.day.isAfter(date)) c,
    ];
    final coming = [
      for (final c in charges)
        if (c.day.isAfter(date) && between(date, c.day) <= comingDays) c,
    ];
    double sum(bool collect) => due
        .where((c) => c.collect == collect)
        .fold(0.0, (total, c) => total + c.amount);
    final collect = sum(true);
    final pay = sum(false);

    String kind(DueCharge c) =>
        t(c.principal != null ? 'w_interest' : 'w_recurring');
    String state(DueCharge c) {
      final late = between(c.day, date);
      if (late == 0) return t(c.collect ? 'w_today' : 'w_pay_today');
      final values = {'n': '$late'};
      if (late == 1) {
        return t(c.collect ? 'w_late_one' : 'w_pay_late_one', values);
      }
      return t(c.collect ? 'w_late' : 'w_pay_late', values);
    }

    Map<String, Object> row(DueCharge c, String sub) => {
      'name': c.name,
      'sub': '${kind(c)} · $sub',
      'amount': money(c.amount),
      'collect': c.collect,
      'link': '$customerLink${c.customerId}',
    };

    final (earned, total) = interest(date);
    final next = coming.isEmpty
        ? ''
        : t('w_next', {
            'name': coming.first.name,
            'date': short(coming.first.day),
          });
    final first = due.firstOrNull;

    return {
      'day': DateFormat('yyyy-MM-dd').format(date),
      'date': short(date),
      'month': DateFormat('MMMM').format(date),
      'get': money(get),
      'give': money(give),
      'net': money(net),
      'netSign': sign,
      'netLabel': t(
        sign > 0
            ? 'w_net_get'
            : sign < 0
            ? 'w_net_give'
            : 'w_settled',
      ),
      'count': due.length,
      'collect': money(collect),
      'pay': money(pay),
      'hasCollect': collect > 0,
      'hasPay': pay > 0,
      // Oldest first, so what has waited longest is seen.
      'due': [for (final c in due.take(3)) row(c, state(c))],
      'next': [
        for (final c in coming.take(3))
          row(
            c,
            c.collect ? short(c.day) : t('w_you_pay', {'date': short(c.day)}),
          ),
      ],
      'earned': money(earned),
      'earnedOf': t('w_of_month', {'amount': money(total)}),
      'earnedBoth': t('w_of', {'earned': money(earned), 'total': money(total)}),
      'progress': total <= 0 ? 0 : (earned / total * 100).round().clamp(0, 100),
      'nextLine': next,
      'lockLine': first == null
          ? t('w_nothing_due')
          : t(collect > 0 ? 'w_lock_collect' : 'w_lock_pay', {
              'n': '${due.length}',
              'amount': money(collect > 0 ? collect : pay),
            }),
      'lockTitle': first != null
          ? '${first.name} · ${money(first.amount)}'
          : coming.isEmpty
          ? t('w_nothing_due')
          : t('w_next_name', {'name': coming.first.name}),
      'lockSub': first != null
          ? state(first)
          : coming.isEmpty
          ? ''
          : '${kind(coming.first)} · ${short(coming.first.day)}',
      'lockMore': first != null
          ? (due.length > 1 ? t('w_more', {'n': '${due.length - 1}'}) : '')
          : coming.isEmpty
          ? ''
          : money(coming.first.amount),
    };
  }

  return {
    'labels': {
      'app': t('khatabook'),
      'willGet': t('w_will_get'),
      'willGive': t('w_will_give'),
      'get': t('w_get'),
      'give': t('w_give'),
      'due': t('w_due'),
      'dueNow': t('w_due_now'),
      'needAttention': t('w_need_attention'),
      'needsAttention': t('w_needs_attention'),
      'collect': t('w_collect'),
      'pay': t('w_pay'),
      'earned': t('w_earned'),
      'comingUp': t('w_coming_up'),
      'range': t('w_range', {'n': '$comingDays'}),
      'nothingToday': t('w_nothing_due'),
      'noDates': t('w_no_dates'),
      'interestTill': t('w_interest_till'),
      'dueShort': t('w_due_short'),
    },
    'days': [
      for (var i = 0; i < days; i++)
        snapshot(DateTime(today.year, today.month, today.day + i)),
    ],
  };
}
