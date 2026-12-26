import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/database/database.dart';
import 'ledger_model.dart';
import 'ledger_style.dart';

enum LedgerFilter { all, normal, advance }

typedef Translate = String Function(String key, [Map<String, String> values]);

/// The ledger page: top bar, balance, entries and the two add buttons.
class LedgerView extends StatefulWidget {
  final String name;
  final LedgerData data;
  final LedgerFilter filter;
  final Translate t;
  final VoidCallback onBack;

  /// Null hides the reminder button.
  final VoidCallback? onRemind;
  final VoidCallback onExport;

  /// Null until something has been recorded.
  final VoidCallback? onHistory;
  final VoidCallback onSummary;
  final VoidCallback onFilter;
  final VoidCallback onGave;
  final VoidCallback onGot;
  final void Function(LedgerRow row) onRow;
  final void Function(LedgerRow row) onRowLongPress;

  const LedgerView({
    super.key,
    required this.name,
    required this.data,
    required this.filter,
    required this.t,
    required this.onBack,
    required this.onRemind,
    required this.onExport,
    this.onHistory,
    required this.onSummary,
    required this.onFilter,
    required this.onGave,
    required this.onGot,
    required this.onRow,
    required this.onRowLongPress,
  });

  @override
  State<LedgerView> createState() => _LedgerViewState();
}

class _LedgerViewState extends State<LedgerView> {
  static const _fade = Duration(milliseconds: 200);
  final _scroll = ScrollController();

  /// The big amount has scrolled away, so the top bar shows it.
  bool _collapsed = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    final collapsed = _scroll.hasClients && _scroll.offset > 70;
    if (collapsed != _collapsed) setState(() => _collapsed = collapsed);
  }

  @override
  void didUpdateWidget(LedgerView old) {
    super.didUpdateWidget(old);
    // A shorter list can move the scroll position without a scroll event.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onScroll();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    final inset = MediaQuery.viewPaddingOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: c.systemBars,
      child: Scaffold(
        backgroundColor: c.bg,
        // Keep clear of the camera cutout when the phone is sideways.
        body: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            children: [
              _header(c, math.max(22, inset.top)),
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(child: _list(c)),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: _dock(c, math.max(22, inset.bottom)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _iconButton(
    LedgerColors c,
    LedgerIcon icon,
    String label,
    VoidCallback onTap,
  ) => Semantics(
    button: true,
    label: label,
    child: LedgerTap(
      key: ValueKey('ledger-${icon.name}'),
      onTap: onTap,
      radius: BorderRadius.circular(19),
      child: SizedBox(
        width: 38,
        height: 38,
        child: Center(child: LedgerIconView(icon, color: c.text)),
      ),
    ),
  );

  Widget _header(LedgerColors c, double top) {
    final data = widget.data;
    final empty = data.isEmpty;
    return AnimatedContainer(
      duration: _fade,
      curve: Curves.ease,
      padding: EdgeInsets.fromLTRB(16, top, 16, 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: _collapsed ? c.line : c.line.withValues(alpha: 0),
          ),
        ),
      ),
      child: Row(
        children: [
          _iconButton(c, LedgerIcon.back, widget.t('back'), widget.onBack),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (!_scroll.hasClients) return;
                _scroll.animateTo(
                  0,
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeInOut,
                );
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: c.style(16, weight: FontWeight.w600),
                  ),
                  _swap(c),
                ],
              ),
            ),
          ),
          if (widget.onHistory != null) ...[
            const SizedBox(width: 10),
            _iconButton(
              c,
              LedgerIcon.history,
              widget.t('au_title'),
              widget.onHistory!,
            ),
          ],
          if (!empty) ...[
            if (widget.onRemind != null) ...[
              const SizedBox(width: 10),
              _iconButton(
                c,
                LedgerIcon.remind,
                widget.t('l_send_reminder'),
                widget.onRemind!,
              ),
            ],
            const SizedBox(width: 10),
            _iconButton(
              c,
              LedgerIcon.export,
              widget.t('l_export_pdf'),
              widget.onExport,
            ),
          ],
        ],
      ),
    );
  }

  /// "Customer ledger" slides up to make way for the balance.
  Widget _swap(LedgerColors c) {
    Widget line(bool visible, double hiddenAt, Widget child) => AnimatedSlide(
      offset: Offset(0, visible ? 0 : hiddenAt),
      duration: _fade,
      curve: Curves.ease,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: _fade,
        curve: Curves.ease,
        child: child,
      ),
    );

    final total = widget.data.total;
    final mini = !widget.data.isEmpty && _collapsed;
    return SizedBox(
      height: 18,
      width: double.infinity,
      child: ClipRect(
        child: Stack(
          children: [
            line(
              !mini,
              -1,
              Text(
                widget.t('l_customer_ledger'),
                style: c.style(12, color: c.mute, height: 1.5),
              ),
            ),
            if (!widget.data.isEmpty)
              line(
                mini,
                1,
                Text.rich(
                  TextSpan(
                    text: '${_totalLabel(total)} ',
                    style: c.style(12, color: c.mute, height: 1.5),
                    children: [
                      TextSpan(
                        text: rupees(total.abs()),
                        style: c.style(
                          14,
                          weight: FontWeight.w700,
                          color: _totalColor(c, total),
                          height: 1.28,
                        ),
                      ),
                    ],
                  ),
                  key: const ValueKey('ledger-mini-balance'),
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _totalLabel(double total) => widget.t(
    total.abs() < 0.01
        ? 'no_due'
        : total > 0
        ? 'l_youll_get'
        : 'l_youll_give',
  );

  Color _totalColor(LedgerColors c, double total) => total.abs() < 0.01
      ? c.mute
      : total > 0
      ? c.get
      : c.give;

  Widget _list(LedgerColors c) {
    return LayoutBuilder(
      builder: (context, box) {
        final double bottom =
            74 + math.max<double>(22, MediaQuery.viewPaddingOf(context).bottom);
        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: ListView(
            controller: _scroll,
            padding: EdgeInsets.only(bottom: bottom),
            children: widget.data.isEmpty
                ? [_blank(c, math.max(0.0, box.maxHeight - bottom))]
                : [_hero(c), _filterBar(c), ..._rows(c)],
          ),
        );
      },
    );
  }

  Widget _blank(LedgerColors c, double height) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: height),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(44, 80, 44, 0),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(color: c.soft, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: LedgerIconView(
              LedgerIcon.receipt,
              color: c.accent,
              size: 32,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            widget.t('l_no_entries'),
            textAlign: TextAlign.center,
            style: c.style(18, weight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            widget.t('l_add_first', {'name': widget.name}),
            textAlign: TextAlign.center,
            style: c.style(14, color: c.mute),
          ),
          const SizedBox(height: 48),
          LedgerIconView(LedgerIcon.down, color: c.mute),
        ],
      ),
    ),
  );

  Widget _hero(LedgerColors c) {
    final total = widget.data.total;
    final pending = widget.data.pending;
    final kind = chargeKind([
      for (final row in widget.data.rows)
        if (row.item case final item? when item.pending >= 0.01) item,
    ]);
    return AnimatedOpacity(
      opacity: _collapsed ? 0 : 1,
      duration: _fade,
      curve: Curves.ease,
      child: LedgerTap(
        key: const ValueKey('ledger-hero'),
        onTap: widget.onSummary,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 26),
          child: Column(
            children: [
              Text(_totalLabel(total), style: c.style(13, color: c.mute)),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  rupees(total.abs()),
                  key: const ValueKey('ledger-total'),
                  style: c.style(
                    42,
                    weight: FontWeight.w700,
                    color: _totalColor(c, total),
                    spacing: -1.5,
                    figures: true,
                  ),
                ),
              ),
              Text.rich(
                TextSpan(
                  style: c.style(13, color: c.mute),
                  children: [
                    if (pending >= 0.01) ...[
                      TextSpan(
                        text: widget.t('l_pending_line_$kind', {
                          'amount': rupees(pending),
                        }),
                        style: c.style(
                          13,
                          weight: FontWeight.w600,
                          color: c.warn,
                        ),
                      ),
                      const TextSpan(text: ' · '),
                    ],
                    TextSpan(text: widget.t('l_tap_details')),
                  ],
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filterBar(LedgerColors c) {
    final all = widget.filter == LedgerFilter.all;
    final color = all ? c.mute : c.accent;
    final label = widget.t(
      all ? 'l_all_entries' : 'transaction_filter_${widget.filter.name}',
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Align(
        alignment: Alignment.centerRight,
        child: LedgerTap(
          key: const ValueKey('ledger-filter'),
          onTap: widget.onFilter,
          color: c.soft,
          radius: BorderRadius.circular(99),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: c.style(
                    13,
                    weight: FontWeight.w600,
                    color: color,
                    height: 18 / 13,
                  ),
                ),
                const SizedBox(width: 4),
                LedgerIconView(
                  LedgerIcon.chevron,
                  color: color,
                  size: 14,
                  stroke: 2.4,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _rows(LedgerColors c) {
    final shown = widget.data.rows.where(
      (r) =>
          widget.filter == LedgerFilter.all ||
          (widget.filter == LedgerFilter.advance) == (r.item != null),
    );
    final widgets = <Widget>[];
    var month = '';
    var divider = false;
    for (final row in shown) {
      final m = DateFormat('MMMM yyyy').format(row.tx.date);
      if (m != month) {
        month = m;
        divider = false;
        widgets.add(LedgerHeading(m));
      }
      widgets.add(_row(c, row, divider));
      divider = true;
    }
    return widgets;
  }

  Widget _row(LedgerColors c, LedgerRow row, bool divider) {
    final tx = row.tx;
    final item = row.item;
    final note = item?.isRecurring == true && item!.schedule != null
        ? item.schedule!.note
        : tx.notes ?? '';
    final struck = item == null && (tx.isPaid || tx.isExcluded);
    final type = item?.type ?? tx.type;
    // What has been paid back of the entry, or of a loan's principal.
    final loan = item != null && !item.isRecurring;
    final paid = item == null || loan ? tx.partPaid : 0.0;
    final part = paid > 0 && !tx.isExcluded && tx.due > 0 && !tx.isPaid;
    final receipts = paid > 0 ? widget.data.paymentsOn(tx.id) : const [];
    final lastPaid = receipts.isEmpty
        ? null
        : DateFormat('d MMM').format(receipts.last.paidAt);

    return LedgerLine(
      key: ValueKey('ledger-row-${tx.id}'),
      divider: divider,
      onTap: () => widget.onRow(row),
      onLongPress: () => widget.onRowLongPress(row),
      leading: SizedBox(
        width: 30,
        child: Column(
          children: [
            Text(
              DateFormat('dd').format(tx.date),
              style: c.style(16, weight: FontWeight.w600, height: 1.1),
            ),
            Text(
              DateFormat('MMM').format(tx.date),
              style: c.style(
                10,
                weight: FontWeight.w500,
                color: c.mute,
                height: 1.1,
              ),
            ),
          ],
        ),
      ),
      middle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              text: note.isEmpty ? widget.t('no_details') : note,
              children: [
                if (item != null)
                  TextSpan(
                    text: item.isRecurring ? ' ↻' : ' %',
                    style: c.style(
                      12,
                      weight: FontWeight.w700,
                      color: c.accent,
                    ),
                  ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: c.style(15, weight: FontWeight.w500),
          ),
          if (item == null)
            Text(
              DateFormat('h:mm a').format(tx.date),
              style: c.style(12, color: c.mute),
            )
          else ...[
            Text(_itemMeta(item), style: c.style(12, color: c.mute)),
            Text(
              item.pending >= 0.01
                  ? widget.t('l_amount_pending', {
                      'amount': rupees(item.pending),
                    })
                  : widget.t('l_up_to_date'),
              style: c.style(12, color: item.pending >= 0.01 ? c.give : c.mute),
            ),
          ],
          if (part)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 2),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: LinearProgressIndicator(
                  value: (paid / tx.amount).clamp(0, 1),
                  minHeight: 5,
                  color: c.get,
                  backgroundColor: c.line,
                ),
              ),
            ),
          if (lastPaid != null)
            Text(
              widget.t(
                tx.due <= 0
                    ? 'pp_full_on'
                    : receipts.length == 1
                    ? 'pp_one_payment'
                    : 'pp_many_payments',
                {'count': '${receipts.length}', 'date': lastPaid},
              ),
              style: c.style(12, color: c.mute),
            ),
        ],
      ),
      end: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (part) ...[
            Text.rich(
              TextSpan(
                text: rupees(paid),
                style: c.style(
                  15,
                  weight: FontWeight.w600,
                  color: c.get,
                  figures: true,
                ),
                children: [
                  TextSpan(
                    text: ' / ${rupees(tx.amount)}',
                    style: c.style(15, color: c.mute, figures: true),
                  ),
                ],
              ),
              key: ValueKey('ledger-part-${tx.id}'),
            ),
            Text(widget.t('pp_paid_small'), style: c.style(11, color: c.mute)),
            Text(
              widget.t('pp_amount_left', {'amount': rupees(tx.due)}),
              style: c.style(
                13,
                weight: FontWeight.w600,
                color: c.amount(type),
                figures: true,
              ),
            ),
          ] else
            Opacity(
              opacity: struck ? 0.45 : 1,
              child: Text(
                rupees(item?.amount ?? tx.amount),
                style: c.style(
                  15,
                  weight: FontWeight.w600,
                  color: c.amount(type),
                  figures: true,
                  decoration: struck ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
          Text(
            widget.t('l_bal', {
              'amount':
                  '${row.balance <= -0.01 ? '−' : ''}'
                  '${rupees(row.balance.abs())}',
            }),
            key: ValueKey('ledger-balance-${tx.id}'),
            style: c.style(11, color: c.mute, figures: true),
          ),
        ],
      ),
    );
  }

  /// "2% monthly · next 10 Jan", "Monthly · next 1 Jan" or "… · stopped".
  String _itemMeta(LedgerItem item) {
    final upcoming = Upcoming.of(item);
    final period = widget.t('l_${item.period.toLowerCase()}');
    final rate = item.parent.interestRate;
    final what = item.isRecurring || rate == null
        ? toBeginningOfSentenceCase(period)
        : '${rateText(rate)}% $period';
    final when = upcoming == null
        ? widget.t(item.repaid ? 'pp_repaid' : 'l_stopped_meta')
        : widget.t('l_next_meta', {
            'date': DateFormat('d MMM').format(upcoming.date),
          });
    return '$what · $when';
  }

  Widget _dock(LedgerColors c, double bottom) {
    Widget button(Key key, String label, Color color, VoidCallback onTap) =>
        Expanded(
          child: LedgerTap(
            key: key,
            onTap: onTap,
            color: c.soft,
            radius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: c.style(15, weight: FontWeight.w600, color: color),
              ),
            ),
          ),
        );

    return Container(
      padding: EdgeInsets.fromLTRB(16, 12, 16, bottom),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c.bg.withValues(alpha: 0), c.bg],
          stops: const [0, 0.3],
        ),
      ),
      child: Row(
        children: [
          button(
            const ValueKey('ledger-gave'),
            widget.t('l_dock_gave'),
            c.give,
            widget.onGave,
          ),
          const SizedBox(width: 10),
          button(
            const ValueKey('ledger-got'),
            widget.t('l_dock_got'),
            c.get,
            widget.onGot,
          ),
        ],
      ),
    );
  }
}
