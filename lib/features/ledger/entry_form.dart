import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/database/database.dart';
import '../../core/ui/popups.dart';

/// What the entry form holds when Save is tapped.
typedef EntryDraft = ({
  double amount,
  String notes,
  DateTime date,
  bool interest,
  double? rate,
  String period,
  bool recurring,
  String frequency,
  bool excluded,
});

/// The sheet to add or change a "you gave" or "you got" entry.
class EntryForm extends StatefulWidget {
  final String type;
  final Transaction? existing;

  /// The schedule of [existing] when it is a recurring payment.
  final RecurringTransaction? schedule;

  /// Saves the entry. False leaves the form open.
  final Future<bool> Function(EntryDraft draft) onSave;

  const EntryForm({
    super.key,
    required this.type,
    required this.onSave,
    this.existing,
    this.schedule,
  });

  @override
  State<EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<EntryForm> {
  late final _amount = TextEditingController(
    text: _plain(widget.schedule?.amount ?? widget.existing?.amount),
  );
  late final _notes = TextEditingController(text: widget.existing?.notes ?? '');
  late final _rate = TextEditingController(
    text: _plain(widget.existing?.interestRate),
  );
  late bool _interest = widget.existing?.interestRate != null;
  late String _period = widget.existing?.interestPeriod ?? 'MONTHLY';
  late bool _recurring = widget.existing?.isRecurringParent ?? false;
  late String _frequency = widget.schedule?.frequency ?? 'MONTHLY';
  late bool _excluded = widget.existing?.isExcluded ?? false;
  late DateTime _date = widget.existing?.date ?? DateTime.now();
  late TimeOfDay _time = TimeOfDay.fromDateTime(_date);
  String? _error;
  bool _saving = false;

  /// An existing recurring payment stays recurring.
  bool get _isSchedule => widget.existing?.isRecurringParent ?? false;

  bool get _showInterest =>
      !_isSchedule && widget.existing?.isInterestEntry != true;

  bool get _showRecurring => widget.existing == null || _isSchedule;

  /// 50000.0 → "50000", 451.61 → "451.61".
  static String _plain(double? value) => value == null
      ? ''
      : value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : '$value';

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    _rate.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _amount.text.trim();
    final amount = double.tryParse(text);
    final rate = double.tryParse(_rate.text.trim());
    final interest = _showInterest && _interest;
    final error = text.isEmpty
        ? 'p_enter_amount'
        : amount == null || amount <= 0
        ? 'p_valid_amount'
        : interest && (rate == null || rate <= 0)
        ? 'p_enter_rate'
        : null;
    if (error != null) {
      setState(() => _error = popText(context, error));
      return;
    }

    setState(() => _saving = true);
    final saved = await widget.onSave((
      amount: amount!,
      notes: _notes.text.trim(),
      date: DateTime(
        _date.year,
        _date.month,
        _date.day,
        _time.hour,
        _time.minute,
      ),
      // An interest entry keeps what it has; the form does not offer it.
      interest: _interest,
      rate: _interest ? rate : null,
      period: _period,
      recurring: _recurring,
      frequency: _frequency,
      excluded: _excluded,
    ));
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    String t(String key) => popText(context, key);
    final color = c.amount(widget.type);
    final large = c.style(
      42,
      weight: FontWeight.w700,
      color: color,
      spacing: -1.5,
      figures: true,
    );
    final periods = {
      'DAILY': t('freq_daily'),
      'MONTHLY': t('freq_monthly'),
      'YEARLY': t('freq_yearly'),
    };

    return PopScaffold(
      title: t(
        widget.existing != null
            ? 'p_edit_entry'
            : widget.type == 'GAVE'
            ? 'l_you_gave'
            : 'l_you_got',
      ),
      titleColor: color,
      footer: PopButton(
        key: const ValueKey('entry-save'),
        label: t('p_save'),
        color: widget.type == 'GAVE'
            ? const Color(0xFFDC2626)
            : const Color(0xFF059669),
        onTap: _saving ? null : _save,
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('₹', style: large),
              const SizedBox(width: 4),
              Flexible(
                child: IntrinsicWidth(
                  child: TextField(
                    key: const ValueKey('entry-amount'),
                    controller: _amount,
                    autofocus: widget.existing == null,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: large,
                    cursorColor: color,
                    onChanged: (_) => setState(() => _error = null),
                    decoration: InputDecoration(
                      isCollapsed: true,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      hintText: '0',
                      hintStyle: large.copyWith(
                        color: color.withValues(alpha: 0.35),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        PopError(_error),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
          child: PopField(
            key: const ValueKey('entry-note'),
            controller: _notes,
            hint: t('p_note'),
            capitalization: TextCapitalization.sentences,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Row(
            children: [
              Expanded(
                child: PopChip(
                  key: const ValueKey('entry-date'),
                  icon: PopIcons.date,
                  label: DateFormat('dd MMM yyyy').format(_date),
                  onTap: () async {
                    final picked = await pickDate(context, initial: _date);
                    if (picked != null) setState(() => _date = picked);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PopChip(
                  key: const ValueKey('entry-time'),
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
        if (_showInterest) ...[
          PopSwitch(
            key: const ValueKey('entry-interest'),
            title: t('p_interest'),
            about: t('p_interest_about'),
            value: _interest,
            onChanged: (on) => setState(() {
              _interest = on;
              if (on) _recurring = false;
              _error = null;
            }),
          ),
          if (_interest)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
              child: Column(
                children: [
                  PopField(
                    key: const ValueKey('entry-rate'),
                    controller: _rate,
                    hint: t('p_rate'),
                    suffix: '%',
                    keyboard: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => setState(() => _error = null),
                  ),
                  const SizedBox(height: 8),
                  PopSegments<String>(
                    values: periods,
                    selected: _period,
                    onChanged: (v) => setState(() => _period = v),
                  ),
                ],
              ),
            ),
        ],
        if (_showRecurring) ...[
          PopSwitch(
            key: const ValueKey('entry-recurring'),
            title: t('p_recurring'),
            about: t('p_recurring_about'),
            value: _recurring,
            divider: _showInterest,
            onChanged: _isSchedule
                ? null
                : (on) => setState(() {
                    _recurring = on;
                    if (on) _interest = false;
                    _error = null;
                  }),
          ),
          if (_recurring)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
              child: PopSegments<String>(
                values: periods,
                selected: _frequency,
                onChanged: (v) => setState(() => _frequency = v),
              ),
            ),
        ],
        if (!_recurring)
          PopSwitch(
            key: const ValueKey('entry-exclude'),
            title: t('p_exclude'),
            about: t('p_exclude_about'),
            value: _excluded,
            divider: _showInterest || _showRecurring,
            onChanged: (on) => setState(() => _excluded = on),
          ),
      ],
    );
  }
}
