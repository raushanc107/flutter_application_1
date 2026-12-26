/// What the Reports screen draws once its figures are ready, and the grey
/// shapes shown while they are being worked out.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/ui/popups.dart';
import 'report_charts.dart';
import 'report_data.dart';

String _date(DateTime d) => DateFormat('d MMM').format(d);

/// The label under a step of a chart. [many] asks for the shortest form.
String stepLabel(ReportStep step, {bool many = false}) => switch (step.kind) {
  StepKind.day => DateFormat(many ? 'd' : 'E').format(step.start),
  StepKind.week =>
    step.start.month == step.end.month
        ? step.start.day == step.end.day
              ? '${step.start.day}'
              : '${step.start.day}–${step.end.day}'
        : DateFormat('d/M').format(step.start),
  StepKind.month => DateFormat(many ? 'MMMMM' : 'MMM').format(step.start),
  StepKind.year => '${step.start.year}',
};

/// The fuller name of a step, for the line above a chart.
String stepName(ReportStep step) => switch (step.kind) {
  StepKind.day => _date(step.start),
  StepKind.week => '${_date(step.start)} – ${_date(step.end)}',
  StepKind.month => DateFormat('MMMM').format(step.start),
  StepKind.year => '${step.start.year}',
};

/// One part of the page, separated from the one above by a band.
class _Block extends StatelessWidget {
  final bool first;
  final List<Widget> children;

  const _Block(this.children, {this.first = false});

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      decoration: first
          ? null
          : BoxDecoration(
              border: Border(top: BorderSide(color: c.soft, width: 8)),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

Widget _heading(LedgerColors c, String text) => Text(
  text,
  style: c.style(13, weight: FontWeight.w500, color: c.mute),
);

Widget _big(LedgerColors c, String text, [Color? color]) => Text(
  text,
  style: c.style(
    26,
    weight: FontWeight.w700,
    color: color,
    height: 1.35,
    spacing: -.6,
    figures: true,
  ),
);

Widget _sub(LedgerColors c, String text) =>
    Text(text, style: c.style(13, color: c.mute, figures: true));

Widget _empty(LedgerColors c, String text) => Padding(
  padding: const EdgeInsets.only(top: 26, bottom: 10),
  child: Text(
    text,
    textAlign: TextAlign.center,
    style: c.style(13, color: c.mute),
  ),
);

Widget _key(LedgerColors c, Color color, String text, [String? value]) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(3),
      ),
    ),
    const SizedBox(width: 6),
    Text(text, style: c.style(13, color: c.mute)),
    if (value != null) ...[
      const SizedBox(width: 6),
      Text(value, style: c.style(13, weight: FontWeight.w700, figures: true)),
    ],
  ],
);

/// A thin bar filled to [part] of its width.
Widget _meter(Color track, Color fill, double part, double height) => ClipRRect(
  borderRadius: BorderRadius.circular(height),
  child: Container(
    height: height,
    color: track,
    alignment: Alignment.centerLeft,
    child: FractionallySizedBox(
      widthFactor: part.clamp(0.0, 1.0),
      heightFactor: 1,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(height),
        ),
      ),
    ),
  ),
);

class _PeriodPill extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _PeriodPill(this.label, this.onTap);

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: LedgerTap(
          key: const ValueKey('report-period'),
          color: c.soft,
          radius: BorderRadius.circular(99),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 12, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: c.style(13, weight: FontWeight.w600)),
                const SizedBox(width: 4),
                HomeIcon('M6 9l6 6 6-6', color: c.mute, size: 14, stroke: 2.4),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ReportView extends StatefulWidget {
  final Report report;

  /// What the period is called on the pill at the top.
  final String period;
  final VoidCallback onPeriod;
  final ValueChanged<String> onOpenCustomer;

  const ReportView({
    super.key,
    required this.report,
    required this.period,
    required this.onPeriod,
    required this.onOpenCustomer,
  });

  @override
  State<ReportView> createState() => _ReportViewState();
}

class _ReportViewState extends State<ReportView> {
  int? _point;
  int _bar = -1;
  int _month = -1;
  int _slice = -1;
  bool _owed = true;
  final Set<String> _open = {};

  @override
  void didUpdateWidget(ReportView old) {
    super.didUpdateWidget(old);
    if (old.report != widget.report) {
      _point = null;
      _bar = _month = _slice = -1;
    }
  }

  String t(String key, [Map<String, String> values = const {}]) =>
      popText(context, key, values);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _PeriodPill(widget.period, widget.onPeriod),
      _income(),
      _sides(),
      _balance(),
      _gaveGot(),
      _shares(),
      _followUp(),
    ],
  );

  Widget _income() {
    final c = LedgerColors.of(context);
    final colors = ChartColors.of(context);
    final r = widget.report;
    final net = r.earned - r.paid;
    final names = [
      for (var m = 1; m <= 12; m++)
        DateFormat('MMMM').format(DateTime(r.year, m)),
    ];
    final borrowed = r.months.any((m) => m.paid > 0);
    Widget figure(String label, double value, Color? color) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: c.style(12, color: c.mute)),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              rupees(value),
              style: c.style(
                18,
                weight: FontWeight.w700,
                color: color,
                figures: true,
              ),
            ),
          ),
        ],
      ),
    );
    String picked() {
      if (_month < 0) {
        return r.year == DateTime.now().year
            ? t('r_by_month')
            : t('r_by_month_of', {'year': '${r.year}'});
      }
      final m = r.months[_month];
      return t(borrowed ? 'r_month_all' : 'r_month', {
        'month': names[_month],
        'received': rupees(m.received),
        'pending': rupees(m.pending),
        'paid': rupees(m.paid),
      });
    }

    return _Block(first: true, [
      _heading(c, t('r_income')),
      _big(c, '${net < 0 ? '-' : ''}${rupees(net)}', net < 0 ? c.give : c.get),
      const SizedBox(height: 10),
      Row(
        children: [
          figure(t('r_earned'), r.earned, null),
          figure(t('r_paid'), r.paid, r.paid > 0 ? c.give : null),
          figure(t('r_due'), r.due, r.due > 0 ? c.warn : null),
        ],
      ),
      const SizedBox(height: 14),
      _sub(c, picked()),
      IncomeChart(
        key: const ValueKey('report-income'),
        received: [for (final m in r.months) m.received],
        pending: [for (final m in r.months) m.pending],
        paid: [for (final m in r.months) m.paid],
        inPeriod: [for (final m in r.months) m.inPeriod],
        labels: [for (final n in names) n.substring(0, 1)],
        selected: _month,
        onSelect: (i) => setState(() => _month = i),
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 16,
        children: [
          _key(c, colors.got, t('r_received')),
          _key(c, colors.due, t('r_pending')),
          if (borrowed) _key(c, colors.gave, t('r_paid')),
        ],
      ),
    ]);
  }

  String _title(ChargeItem item) {
    if (item.rate == null) {
      return item.note.isEmpty
          ? t('r_interest')
          : t('r_recurring', {'note': item.note});
    }
    final rate = item.rate!;
    final per = t(switch (item.ratePeriod) {
      'DAILY' => 'r_a_day',
      'YEARLY' => 'r_a_year',
      _ => 'r_a_month',
    });
    final shown = rate == rate.roundToDouble() ? '${rate.round()}' : '$rate';
    return '${rupees(item.principal)} · $shown% $per';
  }

  String _state(ChargeItem item) {
    if (!item.running) {
      return item.stoppedAt == null
          ? t('r_stopped')
          : t('r_stopped_on', {'date': _date(item.stoppedAt!)});
    }
    return item.nextDate == null
        ? ''
        : t('r_next', {
            'amount': rupees(item.nextAmount),
            'date': _date(item.nextDate!),
          });
  }

  Widget _sides() {
    final c = LedgerColors.of(context);
    final r = widget.report;
    return _Block([
      _heading(c, t('r_earn_from')),
      if (r.earnFrom.isEmpty)
        _empty(c, t('r_earn_none'))
      else
        ..._groups(r.earnFrom, true),
      const SizedBox(height: 18),
      _heading(c, t('r_pay_to')),
      if (r.payTo.isEmpty)
        _empty(c, t('r_pay_none'))
      else
        ..._groups(r.payTo, false),
    ]);
  }

  List<Widget> _groups(List<ChargeGroup> groups, bool earning) {
    final c = LedgerColors.of(context);
    final colors = ChartColors.of(context);
    final top = groups.first.value;
    return [
      for (final (i, group) in groups.indexed)
        Builder(
          builder: (context) {
            final id = '${earning ? 'in' : 'out'}-${group.customerId}';
            final many = group.items.length > 1;
            final open = _open.contains(id);
            final running = group.running;
            final one = group.items.first;
            final about = !many
                ? [
                    _title(one),
                    _state(one),
                  ].where((s) => s.isNotEmpty).join(' · ')
                : running.isEmpty
                ? t('r_all_stopped')
                : t('r_running', {
                    'n': '${running.length}',
                    'amount': rupees(group.monthly),
                  });
            return Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: i == 0
                  ? null
                  : BoxDecoration(
                      border: Border(top: BorderSide(color: c.line)),
                    ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    button: true,
                    expanded: many ? open : null,
                    child: GestureDetector(
                      key: ValueKey('who-$id'),
                      behavior: HitTestBehavior.opaque,
                      onTap: many
                          ? () => setState(
                              () => open ? _open.remove(id) : _open.add(id),
                            )
                          : () => widget.onOpenCustomer(group.customerId),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  group.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: c.style(15, weight: FontWeight.w500),
                                ),
                              ),
                              if (many) ...[
                                const SizedBox(width: 4),
                                AnimatedRotation(
                                  turns: open ? .5 : 0,
                                  duration: const Duration(milliseconds: 200),
                                  child: HomeIcon(
                                    'M6 9l6 6 6-6',
                                    color: c.mute,
                                    size: 14,
                                  ),
                                ),
                              ],
                              const Spacer(),
                              const SizedBox(width: 10),
                              Text(
                                rupees(group.value),
                                style: c.style(
                                  15,
                                  weight: FontWeight.w700,
                                  color: earning ? c.get : c.give,
                                  figures: true,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          _meter(
                            c.soft,
                            earning ? colors.got : colors.gave,
                            group.value / top,
                            6,
                          ),
                          const SizedBox(height: 5),
                          Text(about, style: c.style(12, color: c.mute)),
                        ],
                      ),
                    ),
                  ),
                  if (many && open) _items(group),
                ],
              ),
            );
          },
        ),
    ];
  }

  Widget _items(ChargeGroup group) {
    final c = LedgerColors.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 4),
      decoration: BoxDecoration(
        color: c.soft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final item in group.items)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.line)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _title(item),
                          style: c.style(14, weight: FontWeight.w500),
                        ),
                        Text(
                          [
                            _state(item),
                            if (item.running && item.built > 0)
                              t('r_built', {'amount': rupees(item.built)}),
                          ].where((s) => s.isNotEmpty).join(' · '),
                          style: c.style(12, color: c.mute),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        rupees(item.value),
                        style: c.style(
                          15,
                          weight: FontWeight.w700,
                          figures: true,
                        ),
                      ),
                      if (item.pending > 0)
                        Text(
                          t('r_pending_of', {'amount': rupees(item.pending)}),
                          style: c.style(12, color: c.warn, figures: true),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          LedgerTap(
            key: ValueKey('open-${group.customerId}'),
            onTap: () => widget.onOpenCustomer(group.customerId),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 10, 0, 8),
              child: Text(
                t('r_open', {'name': group.name}),
                textAlign: TextAlign.center,
                style: c.style(13, weight: FontWeight.w600, color: c.accent),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _balance() {
    final c = LedgerColors.of(context);
    final r = widget.report;
    // When the user owes more than is owed to them, the line shows that side.
    final sign = r.balance < 0 ? -1.0 : 1.0;
    final values = [
      r.startBalance * sign,
      for (final s in r.steps) s.balance * sign,
    ];
    final many = r.steps.length > 8;
    final point = (_point ?? values.length - 1).clamp(0, values.length - 1);
    final last = point == values.length - 1;
    final change = values[point] - values.first;
    final when = point == 0
        ? t('r_at_start')
        : last
        ? t('today')
        : t('r_end_of', {'step': stepName(r.steps[point - 1])});
    return _Block([
      _heading(c, t(sign < 0 ? 'r_over_give' : 'r_over_get')),
      _big(c, '${values[point] < 0 ? '-' : ''}${rupees(values[point])}'),
      _sub(
        c,
        point == 0 || change.abs() < 0.005
            ? when
            : '$when · ${change > 0 ? '▲' : '▼'} ${rupees(change)} '
                  '${t('r_since')}',
      ),
      LineChart(
        key: const ValueKey('report-line'),
        values: values,
        labels: [for (final s in r.steps) stepLabel(s, many: many)],
        startLabel: t('r_start'),
        selected: point,
        onSelect: (i) => setState(() => _point = i),
      ),
    ]);
  }

  Widget _gaveGot() {
    final c = LedgerColors.of(context);
    final colors = ChartColors.of(context);
    final r = widget.report;
    final many = r.steps.length > 8;
    final gave = [for (final s in r.steps) s.gave];
    final got = [for (final s in r.steps) s.got];
    final totalGave = gave.fold(0.0, (a, b) => a + b);
    final totalGot = got.fold(0.0, (a, b) => a + b);
    final picked = _bar >= 0 && _bar < r.steps.length ? _bar : -1;
    final a = picked < 0 ? totalGave : gave[picked];
    final b = picked < 0 ? totalGot : got[picked];
    return _Block([
      _heading(c, t('r_gave_got')),
      if (totalGave + totalGot == 0)
        _empty(c, t('r_no_entries'))
      else ...[
        _big(
          c,
          (a - b).abs() < 0.005
              ? t('r_even')
              : t(a > b ? 'r_more_gave' : 'r_more_got', {
                  'amount': rupees(a - b),
                }),
        ),
        _sub(c, picked < 0 ? t('r_whole') : stepName(r.steps[picked])),
        const SizedBox(height: 6),
        Wrap(
          spacing: 16,
          children: [
            _key(c, colors.gave, t('l_you_gave'), rupees(a)),
            _key(c, colors.got, t('l_you_got'), rupees(b)),
          ],
        ),
        BarChart(
          key: const ValueKey('report-bars'),
          gave: gave,
          got: got,
          labels: [for (final s in r.steps) stepLabel(s, many: many)],
          selected: picked,
          onSelect: (i) => setState(() => _bar = i),
        ),
      ],
      if (r.lent > 0) ...[
        const SizedBox(height: 12),
        _sub(c, t('r_back', {'n': '${(r.returned / r.lent * 100).round()}'})),
      ],
    ]);
  }

  Widget _shares() {
    final c = LedgerColors.of(context);
    final colors = ChartColors.of(context);
    final all = _owed ? widget.report.get : widget.report.give;
    final total = all.fold(0.0, (sum, s) => sum + s.amount);
    // The four largest, and everyone else together.
    final parts = [
      for (final s in all.take(4)) (s.name, s.amount),
      if (all.length > 4)
        (t('r_others'), all.skip(4).fold(0.0, (sum, s) => sum + s.amount)),
    ];
    final fills = [
      for (var i = 0; i < parts.length; i++)
        i < 4 ? colors.slices[i] : colors.rest,
    ];
    final picked = _slice < parts.length ? _slice : -1;

    Widget segment(bool owed, String label) => Expanded(
      child: Semantics(
        selected: _owed == owed,
        child: LedgerTap(
          key: ValueKey('shares-${owed ? 'get' : 'give'}'),
          radius: BorderRadius.circular(11),
          color: _owed == owed ? c.bg : c.soft,
          onTap: () => setState(() {
            _owed = owed;
            _slice = -1;
          }),
          child: SizedBox(
            height: 36,
            child: Center(
              child: Text(
                label,
                style: c.style(
                  13,
                  weight: FontWeight.w600,
                  color: _owed == owed ? c.text : c.mute,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return _Block([
      _heading(c, t('r_who')),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: c.soft,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            segment(true, t('r_get')),
            const SizedBox(width: 4),
            segment(false, t('r_give')),
          ],
        ),
      ),
      if (parts.isEmpty)
        _empty(c, t(_owed ? 'r_none_get' : 'r_none_give'))
      else ...[
        DonutChart(
          key: const ValueKey('report-donut'),
          values: [for (final p in parts) p.$2],
          colors: fills,
          value: rupees(picked < 0 ? total : parts[picked].$2),
          caption: picked < 0 ? t('r_in_total') : parts[picked].$1,
          selected: picked,
          onSelect: (i) => setState(() => _slice = i),
        ),
        for (final (i, part) in parts.indexed)
          Opacity(
            opacity: picked < 0 || picked == i ? 1 : .4,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _slice = picked == i ? -1 : i),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: i == 0
                    ? null
                    : BoxDecoration(
                        border: Border(top: BorderSide(color: c.line)),
                      ),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: fills[i],
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        part.$1,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: c.style(14, weight: FontWeight.w500),
                      ),
                    ),
                    Text(
                      part.$2 / total < .01
                          ? '<1%'
                          : '${(part.$2 / total * 100).round()}%',
                      style: c.style(13, color: c.mute, figures: true),
                    ),
                    const SizedBox(width: 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 76),
                      child: Text(
                        rupees(part.$2),
                        textAlign: TextAlign.right,
                        style: c.style(
                          14,
                          weight: FontWeight.w700,
                          figures: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ]);
  }

  Widget _followUp() {
    final c = LedgerColors.of(context);
    final colors = ChartColors.of(context);
    final r = widget.report;
    final total = r.ages.fold(0.0, (a, b) => a + b);
    final top = r.ages.fold(0.0, math.max);
    const bands = ['r_age_1', 'r_age_2', 'r_age_3', 'r_age_4'];
    return _Block([
      _heading(c, t('r_follow')),
      if (total <= 0)
        _empty(c, t('r_none_get'))
      else ...[
        const SizedBox(height: 4),
        Text(
          r.ages[3] > 0
              ? t('r_waiting', {
                  'old': rupees(r.ages[3]),
                  'total': rupees(total),
                })
              : t('r_waiting_none', {'total': rupees(total)}),
          style: c.style(17, weight: FontWeight.w600),
        ),
        for (final (i, value) in r.ages.indexed)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                SizedBox(
                  width: 92,
                  child: Text(t(bands[i]), style: c.style(13, color: c.mute)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _meter(
                    Colors.transparent,
                    colors.line,
                    value <= 0 ? 0 : math.max(.015, value / top),
                    10,
                  ),
                ),
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 72),
                  child: Text(
                    rupees(value),
                    textAlign: TextAlign.right,
                    style: c.style(13, weight: FontWeight.w700, figures: true),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        for (final (i, f) in r.followUps.indexed)
          GestureDetector(
            key: ValueKey('follow-${f.customerId}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onOpenCustomer(f.customerId),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 11),
              decoration: i == 0
                  ? null
                  : BoxDecoration(
                      border: Border(top: BorderSide(color: c.line)),
                    ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          f.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: c.style(15, weight: FontWeight.w500),
                        ),
                        Text(
                          t(f.everPaid ? 'r_no_money' : 'r_nothing', {
                            'n': '${f.days}',
                          }),
                          style: c.style(12, color: c.mute),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    rupees(f.amount),
                    style: c.style(
                      15,
                      weight: FontWeight.w600,
                      color: c.get,
                      figures: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    ]);
  }
}

/// The shape of the page in grey, pulsing, while the figures are worked out.
class ReportSkeleton extends StatefulWidget {
  const ReportSkeleton({super.key});

  @override
  State<ReportSkeleton> createState() => _ReportSkeletonState();
}

class _ReportSkeletonState extends State<ReportSkeleton>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    Widget bone(double? width, double height, [double radius = 8]) => Align(
      alignment: Alignment.centerLeft,
      child: Container(
        width: width ?? double.infinity,
        height: height,
        margin: const EdgeInsets.only(top: 12),
        decoration: BoxDecoration(
          color: c.soft,
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
    return Semantics(
      label: popText(context, 'r_loading'),
      child: FadeTransition(
        opacity: Tween(begin: .45, end: 1.0).animate(_pulse),
        child: Column(
          children: [
            Center(child: SizedBox(width: 108, child: bone(108, 30, 99))),
            _Block(first: true, [
              bone(180, 14),
              bone(140, 30),
              bone(null, 38),
              bone(null, 110, 14),
            ]),
            _Block([bone(100, 14), bone(null, 40), bone(null, 40)]),
            _Block([bone(160, 14), bone(150, 30), bone(null, 120, 14)]),
          ],
        ),
      ),
    );
  }
}
