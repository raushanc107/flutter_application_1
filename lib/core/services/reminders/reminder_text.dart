/// The words of a due date notification.
library;

import 'package:intl/intl.dart';

import '../../localization/translations.dart';
import 'reminder_plan.dart';

final _whole = NumberFormat('#,##,##0', 'en_IN');
final _paise = NumberFormat('#,##,##0.00', 'en_IN');

String _rupees(double amount) =>
    '₹${((amount - amount.roundToDouble()).abs() < 0.005 ? _whole : _paise).format(amount)}';

({String title, String body}) reminderText(Reminder reminder, String lang) {
  String t(String key, [Map<String, String> values = const {}]) {
    var text = AppTranslations.get(lang, key);
    for (final entry in values.entries) {
      text = text.replaceAll('{${entry.key}}', entry.value);
    }
    return text;
  }

  final charges = reminder.charges;
  double total(bool collect) => charges
      .where((c) => c.collect == collect)
      .fold(0.0, (sum, c) => sum + c.amount);
  final collect = total(true);
  final pay = total(false);
  final one = reminder.customerId != null && (collect == 0 || pay == 0);

  if (one) {
    final first = charges.first;
    final values = {
      'amount': _rupees(collect + pay),
      'name': first.name,
      'date': DateFormat('d MMMM').format(first.day),
    };
    final single = charges.length == 1;
    final interest = first.principal != null;
    if (reminder.followUp) {
      return (
        title: t(first.collect ? 'n_pending_from' : 'n_pending_to', values),
        body: !single
            ? t('n_were_due', values)
            : interest
            ? t('n_interest_was_due', values)
            : t('n_was_due', {...values, 'note': first.note}),
      );
    }
    return (
      title: t(first.collect ? 'n_collect' : 'n_pay', values),
      body: !single
          ? t('n_several_today', {'n': '${charges.length}'})
          : interest
          ? t('n_interest_today', {'principal': _rupees(first.principal!)})
          : t('n_due_today', {'note': first.note}),
    );
  }

  final totals = [
    if (collect > 0) t('n_to_collect', {'amount': _rupees(collect)}),
    if (pay > 0) t('n_to_pay', {'amount': _rupees(pay)}),
  ].join(' · ');
  final names = {for (final c in charges) c.name}.join(', ');
  return (
    title: t(reminder.followUp ? 'n_many_pending' : 'n_many_due', {
      'n': '${charges.length}',
    }),
    body: '$totals\n$names',
  );
}
