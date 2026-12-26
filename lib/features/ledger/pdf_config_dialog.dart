import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/models/pdf_config.dart';
import '../../core/ui/popups.dart';

/// Asks what to put in the PDF. Null when closed without creating one.
Future<PdfConfig?> showPdfSheet(BuildContext context) =>
    showLedgerSheet<PdfConfig>(
      context,
      (_) => const PdfConfigSheet(),
      framed: true,
    );

class PdfConfigSheet extends StatefulWidget {
  const PdfConfigSheet({super.key});

  @override
  State<PdfConfigSheet> createState() => _PdfConfigSheetState();
}

class _PdfConfigSheetState extends State<PdfConfigSheet> {
  DateRange _range = DateRange.all;
  DateTime? _start;
  DateTime? _end;
  StatementType _type = StatementType.full;

  bool get _ready =>
      _type != StatementType.full ||
      _range != DateRange.custom ||
      (_start != null && _end != null);

  Widget _date(String label, DateTime? date, ValueChanged<DateTime> onPick) =>
      Expanded(
        child: PopChip(
          key: ValueKey('pdf-$label'),
          icon: PopIcons.date,
          label: date == null ? label : DateFormat('dd MMM yyyy').format(date),
          filled: date != null,
          onTap: () async {
            final now = DateTime.now();
            final picked = await pickDate(
              context,
              initial: date ?? now,
              last: now,
            );
            if (picked != null) setState(() => onPick(picked));
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    const ranges = {
      DateRange.all: 'All transactions',
      DateRange.last30Days: 'Last 30 days',
      DateRange.last3Months: 'Last 3 months',
      DateRange.last6Months: 'Last 6 months',
      DateRange.lastYear: 'Last year',
      DateRange.custom: 'Custom range',
    };

    return PopScaffold(
      title: 'Export PDF',
      footer: PopButton(
        key: const ValueKey('pdf-create'),
        label: 'Create PDF',
        onTap: _ready
            ? () => Navigator.pop(
                context,
                PdfConfig(
                  type: _type,
                  dateRange: _range,
                  customStartDate: _start,
                  customEndDate: _end,
                ),
              )
            : null,
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
          child: PopSegments<StatementType>(
            values: const {
              StatementType.full: 'Full statement',
              StatementType.paymentRequest: 'Payment request',
            },
            selected: _type,
            onChanged: (v) => setState(() => _type = v),
          ),
        ),
        if (_type == StatementType.full) ...[
          const LedgerHeading('Date range'),
          for (final (i, entry) in ranges.entries.indexed)
            PopPick(
              key: ValueKey('range-${entry.key.name}'),
              title: entry.value,
              selected: entry.key == _range,
              divider: i > 0,
              onTap: () => setState(() => _range = entry.key),
            ),
          if (_range == DateRange.custom)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Row(
                children: [
                  _date('Start date', _start, (d) => _start = d),
                  const SizedBox(width: 10),
                  _date('End date', _end, (d) => _end = d),
                ],
              ),
            ),
        ] else
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
            child: Text(
              'Only the pending interest and recurring payments, to send to '
              'the customer. No date range needed.',
              style: c.style(12, color: c.mute),
            ),
          ),
      ],
    );
  }
}
