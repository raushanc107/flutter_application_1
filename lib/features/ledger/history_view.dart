import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/database/database.dart';
import '../../core/ui/popups.dart';
import 'ledger_model.dart';
import 'ledger_sheets.dart';
import 'ledger_view.dart';

enum HistoryFilter { all, payments, edits, deleted }

bool _shows(HistoryFilter filter, String kind) => switch (filter) {
  HistoryFilter.all => true,
  HistoryFilter.payments => const {
    'payment',
    'payment_removed',
    'waived',
    'paid',
    'unpaid',
  }.contains(kind),
  HistoryFilter.edits => const {
    'amount',
    'note',
    'date',
    'rate',
    'recalculated',
    'excluded',
    'included',
    'stopped',
    'resumed',
  }.contains(kind),
  HistoryFilter.deleted => kind == 'deleted',
};

/// One line of history: what happened, the old and new value, and when.
class HistoryLine extends StatelessWidget {
  final AuditEvent event;
  final Translate t;

  /// Names the entry and leaves the date to the heading above.
  final bool named;

  const HistoryLine(this.event, this.t, {super.key, this.named = false});

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    final data = jsonDecode(event.data) as Map<String, dynamic>;

    String money(Object? value) => rupees((value as num?)?.toDouble() ?? 0);
    String day(Object? value) => value == null
        ? '—'
        : DateFormat('d MMM yyyy, h:mm a').format(DateTime.parse('$value'));
    String rate(Object? value) =>
        value == null ? '—' : '${rateText((value as num).toDouble())}%';
    String text(Object? value) {
      final s = '${value ?? ''}';
      return s.isEmpty ? '—' : s;
    }

    final amount = (data['amount'] as num?)?.toDouble() ?? 0;
    final title = t('au_${event.kind}', {
      'amount': money(data['paid'] ?? data['amount']),
    });
    final (String, String)? change = switch (event.kind) {
      'amount' || 'recalculated' => (money(data['from']), money(data['to'])),
      'note' => (text(data['from']), text(data['to'])),
      'date' => (day(data['from']), day(data['to'])),
      'rate' => (rate(data['from']), rate(data['to'])),
      _ => null,
    };
    final note = '${data['note'] ?? ''}';
    final detail = [
      if (named && note.isNotEmpty) note,
      if (!named && (event.kind == 'added' || event.kind == 'charged'))
        if (note.isNotEmpty) note,
      if (const {'added', 'charged', 'deleted'}.contains(event.kind) &&
          amount > 0 &&
          event.kind == 'deleted')
        t(data['type'] == 'GOT' ? 'l_you_got' : 'l_you_gave'),
      if (data['paidAt'] != null)
        t('au_paid_on', {'date': day(data['paidAt'])}),
      if (data['left'] != null) t('au_left', {'amount': money(data['left'])}),
      DateFormat(named ? 'h:mm a' : 'd MMM yyyy, h:mm a').format(event.at),
    ].join(' · ');

    final dot = switch (event.kind) {
      'payment' || 'paid' => c.get,
      'deleted' || 'payment_removed' => c.give,
      'amount' || 'note' || 'date' || 'rate' || 'recalculated' => c.warn,
      'charged' => c.mute,
      _ => c.accent,
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.only(top: 6, right: 12),
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: c.style(14, weight: FontWeight.w500)),
                if (change != null)
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: change.$1,
                          style: c.style(
                            12,
                            color: c.mute,
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                        TextSpan(
                          text: '  →  ${change.$2}',
                          style: c.style(12, weight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                Text(detail, style: c.style(12, color: c.mute)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Everything that has happened on one customer's ledger. Nothing in it can be
/// changed.
class HistorySheet extends StatefulWidget {
  /// Newest first.
  final List<AuditEvent> events;
  final String name;
  final Translate t;

  const HistorySheet({
    super.key,
    required this.events,
    required this.name,
    required this.t,
  });

  @override
  State<HistorySheet> createState() => _HistorySheetState();
}

class _HistorySheetState extends State<HistorySheet> {
  HistoryFilter _filter = HistoryFilter.all;

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    final t = widget.t;
    final shown = [
      for (final e in widget.events)
        if (_shows(_filter, e.kind)) e,
    ];
    final rows = <Object>[];
    var day = '';
    for (final event in shown) {
      final d = DateFormat('d MMM yyyy').format(event.at);
      if (d != day) rows.add(day = d);
      rows.add(event);
    }

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.82,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle(t('au_title'), t('au_about', {'name': widget.name})),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: PopSegments<HistoryFilter>(
              values: {
                HistoryFilter.all: t('transaction_filter_all'),
                HistoryFilter.payments: t('au_payments'),
                HistoryFilter.edits: t('au_edits'),
                HistoryFilter.deleted: t('au_deleted_tab'),
              },
              selected: _filter,
              onChanged: (filter) => setState(() => _filter = filter),
            ),
          ),
          Expanded(
            child: rows.isEmpty
                ? Center(
                    child: Text(
                      t('au_empty'),
                      style: c.style(13, color: c.mute),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 28),
                    itemCount: rows.length,
                    itemBuilder: (context, i) => switch (rows[i]) {
                      final AuditEvent event => HistoryLine(
                        event,
                        t,
                        named: true,
                      ),
                      final label => LedgerHeading('$label'),
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
