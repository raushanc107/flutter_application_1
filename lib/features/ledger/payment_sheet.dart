import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/database/database.dart';
import '../../core/services/payment_service.dart';
import '../../core/ui/popups.dart';
import 'ledger_model.dart';
import 'ledger_sheets.dart';
import 'ledger_view.dart';

/// What the payment form hands back to be saved.
class PaymentDraft {
  final double amount;
  final DateTime paidAt;
  final bool interestFirst;
  final String? note;

  /// Let go of the interest for the last days of a loan being paid off.
  final bool waive;

  const PaymentDraft(
    this.amount,
    this.paidAt,
    this.interestFirst,
    this.note, {
    this.waive = false,
  });
}

/// A part payment on one entry, or a payment towards a loan.
class PaymentSheet extends StatefulWidget {
  final Transaction entry;

  /// The customer's entries and payments, to show what saving would change.
  final List<Transaction> entries;
  final List<Payment> payments;
  final Translate t;
  final Future<void> Function(PaymentDraft draft) onSave;

  const PaymentSheet({
    super.key,
    required this.entry,
    required this.entries,
    required this.payments,
    required this.t,
    required this.onSave,
  });

  @override
  State<PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends State<PaymentSheet> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  late DateTime _date;
  late TimeOfDay _time;
  bool _interestFirst = true;
  bool _waive = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _date = now;
    _time = TimeOfDay.fromDateTime(now);
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  DateTime get _paidAt =>
      DateTime(_date.year, _date.month, _date.day, _time.hour, _time.minute);

  /// Money cannot change hands before the entry, or in the future.
  bool get _timeAllowed {
    DateTime minute(DateTime d) =>
        DateTime(d.year, d.month, d.day, d.hour, d.minute);
    final now = minute(DateTime.now());
    final start = minute(widget.entry.date);
    // An entry dated ahead can still be paid today.
    final earliest = start.isAfter(now) ? DateUtils.dateOnly(now) : start;
    return !_paidAt.isBefore(earliest) && !_paidAt.isAfter(now);
  }

  double get _value => double.tryParse(_amount.text.trim()) ?? 0;

  PaymentPlan _plan(double amount) => planPayment(
    entry: widget.entry,
    entries: widget.entries,
    payments: widget.payments,
    amount: amount,
    paidAt: _paidAt,
    interestFirst: _interestFirst,
    waive: _waive,
  );

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final note = _note.text.trim();
    await widget.onSave(
      PaymentDraft(
        _value,
        _paidAt,
        _interestFirst,
        note.isEmpty ? null : note,
        waive: _waive,
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  void _fill(double amount) {
    final text = amount == amount.roundToDouble()
        ? amount.toStringAsFixed(0)
        : amount.toStringAsFixed(2);
    setState(() {
      _amount.text = text;
      _amount.selection = TextSelection.collapsed(offset: text.length);
    });
  }

  /// An amount that was "All" stays "All" when what that comes to changes.
  void _setWaive(bool waive) {
    final all = (_value - _plan(0).limit).abs() < 0.005;
    setState(() => _waive = waive);
    if (all) _fill(_plan(0).limit);
  }

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    final t = widget.t;
    final entry = widget.entry;
    final loan = isLoanEntry(entry);
    final limit = _plan(0).limit;
    final value = _value;
    final plan = _plan(value);
    final over = value > limit + 0.005;
    final ok = value > 0 && !over && _timeAllowed;

    final String? error = !_timeAllowed
        ? t('pp_bad_time', {
            'date': DateFormat('d MMM, h:mm a').format(entry.date),
          })
        : over
        ? t('pp_too_much', {'amount': rupees(limit)})
        : null;

    Widget padded(Widget child) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: child,
    );

    final note = entry.notes ?? '';
    return PopScaffold(
      title: t(loan ? 'pp_receive' : 'pp_part'),
      about: t('pp_about', {
        'name': note.isEmpty ? t('no_details') : note,
        'amount': rupees(limit),
      }),
      footer: PopButton(
        key: const ValueKey('payment-save'),
        label: t('pp_save'),
        onTap: ok && !_saving ? _save : null,
      ),
      children: [
        const SizedBox(height: 12),
        padded(
          PopField(
            key: const ValueKey('payment-amount'),
            controller: _amount,
            hint: t(entry.type == 'GAVE' ? 'pp_received' : 'pp_given'),
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            formatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
            ],
            autofocus: true,
            onChanged: (_) => setState(() {}),
          ),
        ),
        padded(
          PopTags<double>(
            values: {
              (limit * 25).round() / 100: '¼',
              (limit * 50).round() / 100: t('pp_half'),
              limit: t('pp_all', {'amount': rupees(limit)}),
            },
            selected: value,
            onChanged: _fill,
          ),
        ),
        if (loan) ...[
          padded(
            PopSegments<bool>(
              values: {
                true: t('pp_interest_first'),
                false: t('pp_principal_only'),
              },
              selected: _interestFirst,
              onChanged: (first) => setState(() => _interestFirst = first),
            ),
          ),
          padded(
            Text(
              t(
                _interestFirst
                    ? 'pp_interest_first_about'
                    : 'pp_principal_about',
              ),
              style: c.style(12, color: c.mute),
            ),
          ),
        ],
        PopError(error),
        if (value > 0 && !over && _timeAllowed)
          if (!loan)
            SheetValue(t('pp_left_after'), rupees(entry.due - plan.toPrincipal))
          else ...[
            if (plan.closingInterest > 0)
              PopSwitch(
                key: const ValueKey('payment-waive'),
                title: t('pp_waive', {'amount': rupees(plan.closingInterest)}),
                about: t('pp_interest_till', {
                  'date': DateFormat('d MMM').format(_paidAt),
                }),
                value: _waive,
                onChanged: _setWaive,
              ),
            SheetValue(t('pp_to_interest'), rupees(plan.toInterest)),
            SheetValue(t('pp_to_principal'), rupees(plan.toPrincipal)),
            SheetValue(t('pp_principal_after'), rupees(plan.principalAfter)),
            for (final change in plan.changes)
              SheetValue(
                t('pp_charge_on', {
                  'date': DateFormat('d MMM').format(change.charge.date),
                }),
                '${rupees(change.charge.amount)} → ${rupees(change.amount)}',
              ),
            SheetValue(
              t('pp_pending_after'),
              rupees(plan.interestPendingAfter),
            ),
          ],
        padded(Text(t('pp_paid_on'), style: c.style(12, color: c.mute))),
        padded(
          Row(
            children: [
              Expanded(
                child: PopChip(
                  key: const ValueKey('payment-date'),
                  icon: PopIcons.date,
                  label: DateFormat('dd MMM yyyy').format(_date),
                  onTap: () async {
                    final now = DateTime.now();
                    final first = entry.date.isAfter(now) ? now : entry.date;
                    final picked = await pickDate(
                      context,
                      initial: _date,
                      first: first,
                      last: now,
                    );
                    if (picked != null) setState(() => _date = picked);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PopChip(
                  key: const ValueKey('payment-time'),
                  icon: PopIcons.time,
                  circle: (12, 12, 8),
                  label: _time.format(context),
                  onTap: () async {
                    final picked = await pickTime(context, initial: _time);
                    if (picked != null) setState(() => _time = picked);
                  },
                ),
              ),
            ],
          ),
        ),
        padded(PopField(controller: _note, hint: t('pp_note'))),
      ],
    );
  }
}
