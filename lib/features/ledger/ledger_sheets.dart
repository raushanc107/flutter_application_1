import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/database/database.dart';

import '../../core/ui/popups.dart';
import 'history_view.dart';
import 'ledger_model.dart';
import 'ledger_view.dart';

/// Slides a panel up over a dimmed page, as in the design. A [framed] child
/// brings its own scrolling and footer; otherwise the whole panel scrolls.
Future<T?> showLedgerSheet<T>(
  BuildContext context,
  WidgetBuilder builder, {
  bool framed = false,
  bool dismissible = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierColor: Colors.transparent,
    barrierDismissible: dismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    transitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (context, _, _) =>
        PopScope(canPop: dismissible, child: builder(context)),
    transitionBuilder: (context, animation, _, child) {
      final c = LedgerColors.of(context);
      final size = MediaQuery.sizeOf(context);
      // iOS can report a wildly wrong keyboard height for a frame while the
      // keyboard moves, so it is held to what a keyboard could take.
      final keyboard = MediaQuery.viewInsetsOf(
        context,
      ).bottom.clamp(0.0, size.height * 0.6);
      final inset = MediaQuery.viewPaddingOf(context);
      final bottom = math.max(28.0, inset.bottom);
      return Stack(
        children: [
          Positioned.fill(
            child: FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: const Interval(0, 0.8, curve: Curves.ease),
              ),
              child: GestureDetector(
                key: const ValueKey('ledger-shade'),
                onTap: dismissible ? () => Navigator.of(context).pop() : null,
                child: const ColoredBox(color: Color(0x77000000)),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: keyboard,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 1.05),
                end: Offset.zero,
              ).animate(CurvedAnimation(parent: animation, curve: Curves.ease)),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.min(
                    size.height * (framed ? 0.92 : 0.86),
                    size.height - keyboard - inset.top,
                  ),
                ),
                child: Material(
                  key: const ValueKey('ledger-sheet'),
                  color: c.bg,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(26),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: SizedBox(
                    width: double.infinity,
                    child: framed
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(height: 10),
                              const _Grab(bottom: 10),
                              Flexible(child: child),
                            ],
                          )
                        : _SheetScroll(bottom: bottom, child: child),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _Grab extends StatelessWidget {
  final double bottom;

  const _Grab({required this.bottom});

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 36,
      height: 4,
      margin: EdgeInsets.only(bottom: bottom),
      decoration: BoxDecoration(
        color: LedgerColors.of(context).line,
        borderRadius: BorderRadius.circular(4),
      ),
    ),
  );
}

class _SheetScroll extends StatelessWidget {
  final double bottom;
  final Widget child;

  const _SheetScroll({required this.bottom, required this.child});

  @override
  Widget build(BuildContext context) {
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: SingleChildScrollView(
        padding: EdgeInsets.only(top: 10, bottom: bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [const _Grab(bottom: 14), child],
        ),
      ),
    );
  }
}

class SheetTitle extends StatelessWidget {
  final String title;
  final String subtitle;

  const SheetTitle(this.title, this.subtitle, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(title, style: c.style(18, weight: FontWeight.w700)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
          child: Text(subtitle, style: c.style(13, color: c.mute)),
        ),
      ],
    );
  }
}

/// A label on the left and a value on the right.
class SheetValue extends StatelessWidget {
  final String label;
  final String value;

  const SheetValue(this.label, this.value, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return _Ruled(
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: c.style(15, color: c.mute)),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            style: c.style(15, weight: FontWeight.w600, figures: true),
          ),
        ],
      ),
    );
  }
}

class _Ruled extends StatelessWidget {
  final Widget child;

  const _Ruled({required this.child});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: LedgerColors.of(context).line)),
    ),
    child: child,
  );
}

/// The amount in large type, labelled "You gave" or "You got".
class SheetAmount extends StatelessWidget {
  final double amount;
  final String type;
  final Translate t;

  const SheetAmount(this.amount, this.type, this.t, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            rupees(amount),
            style: c.style(30, weight: FontWeight.w700, color: c.amount(type)),
          ),
          Text(
            t(type == 'GAVE' ? 'l_you_gave' : 'l_you_got'),
            style: c.style(13, weight: FontWeight.w600, color: c.amount(type)),
          ),
        ],
      ),
    );
  }
}

class SheetActions extends StatelessWidget {
  final List<({String key, String label, VoidCallback onTap})> actions;

  /// The key of an action that removes something, shown in red.
  final String? danger;

  const SheetActions(this.actions, {super.key, this.danger});

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Row(
        children: [
          for (final (i, action) in actions.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              child: LedgerTap(
                key: ValueKey('sheet-${action.key}'),
                onTap: action.onTap,
                color: c.soft,
                radius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    action.label,
                    textAlign: TextAlign.center,
                    style: c.style(
                      14,
                      weight: FontWeight.w600,
                      color: action.key == danger ? c.give : null,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Totals, then every loan and recurring payment.
class SummarySheet extends StatelessWidget {
  final LedgerData data;
  final Translate t;
  final void Function(String id) onItem;

  const SummarySheet({
    super.key,
    required this.data,
    required this.t,
    required this.onItem,
  });

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    final items = data.rows.where((r) => r.item != null).toList();
    final kind = chargeKind(items.map((r) => r.item!));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(
          t('l_balance'),
          t(data.total < 0 ? 'l_total_give' : 'l_total_get', {
            'amount': rupees(data.total.abs()),
          }),
        ),
        SheetValue(
          t('l_loans_entries'),
          rupees((data.total - data.signedPending).abs()),
        ),
        SheetValue(t('l_sum_pending_$kind'), rupees(data.pending)),
        SheetValue(t('l_sum_paid_$kind'), rupees(data.paid)),
        if (items.isNotEmpty) ...[
          LedgerHeading(t('l_ir_heading')),
          for (final (i, row) in items.indexed)
            LedgerLine(
              key: ValueKey('summary-item-${row.tx.id}'),
              divider: i > 0,
              onTap: () => onItem(row.tx.id),
              middle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    itemTitle(row.item!, t),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: c.style(15, weight: FontWeight.w500),
                  ),
                  Text(
                    itemAbout(row.item!, t),
                    style: c.style(12, color: c.mute),
                  ),
                ],
              ),
              end: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    rupees(row.item!.pending),
                    style: c.style(15, weight: FontWeight.w600, figures: true),
                  ),
                  Text(t('l_pending_small'), style: c.style(11, color: c.mute)),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

String itemTitle(LedgerItem item, Translate t) {
  final note = item.isRecurring && item.schedule != null
      ? item.schedule!.note
      : item.parent.notes ?? '';
  return note.isEmpty ? t('no_details') : note;
}

/// "Given 11 Apr 2026 · 2% monthly" or "₹5,000 monthly".
String itemAbout(LedgerItem item, Translate t) {
  final period = t('l_${item.period.toLowerCase()}');
  final date = DateFormat(
    'd MMM yyyy',
  ).format(item.schedule?.startDate ?? item.parent.date);
  final stopped = item.stopped ? ' · ${t('l_stopped_meta')}' : '';
  if (item.isRecurring) {
    final amount = '${rupees(item.amount)} $period';
    return item.stopped
        ? '${t('l_started', {'date': date})} · $amount$stopped'
        : amount;
  }
  final given = t(item.type == 'GAVE' ? 'l_given' : 'l_taken', {'date': date});
  final rate = item.parent.interestRate;
  return rate == null
      ? '$given$stopped'
      : '$given · ${rateText(rate)}% $period$stopped';
}

/// Everything about one loan or recurring payment.
class ItemSheet extends StatelessWidget {
  final LedgerItem item;
  final Translate t;
  final void Function(Transaction record) onMarkPaid;
  final void Function(Transaction record) onRecordLongPress;

  /// A part payment on one charge.
  final void Function(Transaction record)? onPartPay;

  /// A payment towards the loan itself. Null when nothing is owed.
  final VoidCallback? onReceive;

  /// Takes back one receipt.
  final void Function(Payment payment)? onRemovePayment;

  /// This loan's or recurring payment's history, newest first.
  final List<AuditEvent> history;

  /// Null when there is nothing to stop or resume.
  final VoidCallback? onStop;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const ItemSheet({
    super.key,
    required this.item,
    required this.t,
    required this.onMarkPaid,
    required this.onRecordLongPress,
    this.onPartPay,
    this.onReceive,
    this.onRemovePayment,
    this.history = const [],
    required this.onStop,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    final upcoming = Upcoming.of(item);
    final pending = item.pendingRecords;
    final settled = [...item.paidRecords, ...item.excludedRecords];
    final stopLabel = item.isRecurring
        ? (item.stopped ? 'l_resume_recurring' : 'l_stop_recurring')
        : (item.stopped ? 'resume_interest' : 'stop_interest');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(itemTitle(item, t), itemAbout(item, t)),
        SheetAmount(item.amount, item.type, t),
        if (!item.isRecurring && item.parent.partPaid > 0) ...[
          SheetValue(t('pp_principal_left'), rupees(item.parent.due)),
          SheetValue(t('pp_principal_paid'), rupees(item.parent.partPaid)),
        ],
        if (upcoming == null)
          SheetValue(t('l_status'), t(item.repaid ? 'pp_repaid' : 'l_stopped'))
        else
          _upcoming(c, upcoming),
        if (pending.isNotEmpty) ...[
          LedgerHeading(
            t('l_pending_heading', {'amount': rupees(item.pending)}),
            color: c.give,
          ),
          for (final (i, record) in pending.indexed) _record(c, record, i > 0),
        ],
        if (settled.isNotEmpty) ...[
          LedgerHeading(t('l_paid_heading', {'amount': rupees(item.paid)})),
          for (final (i, record) in settled.indexed) _record(c, record, i > 0),
        ],
        if (item.payments.any((p) => p.transactionId == item.parent.id)) ...[
          LedgerHeading(t('pp_payments')),
          for (final (i, payment)
              in item.payments
                  .where((p) => p.transactionId == item.parent.id)
                  .indexed)
            PaymentLine(
              payment,
              t,
              divider: i > 0,
              onTap: onRemovePayment == null
                  ? null
                  : () => onRemovePayment!(payment),
            ),
        ],
        if (onReceive != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: PopButton(
              key: const ValueKey('sheet-receive'),
              label: t('pp_receive'),
              onTap: onReceive,
            ),
          ),
        SheetActions([
          if (onStop != null)
            (key: 'stop', label: t(stopLabel), onTap: onStop!),
          (key: 'edit', label: t('l_edit'), onTap: onEdit),
          (key: 'delete', label: t('l_delete'), onTap: onDelete),
        ]),
        if (history.isNotEmpty) ...[
          LedgerHeading(t('au_of_this')),
          for (final event in history) HistoryLine(event, t),
        ],
      ],
    );
  }

  /// One line: built up so far against the full charge.
  Widget _upcoming(LedgerColors c, Upcoming u) {
    final small = c.style(12, color: c.mute);
    return _Ruled(
      child: Row(
        key: const ValueKey('sheet-upcoming'),
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t(item.isRecurring ? 'l_next_payment' : 'l_next_interest', {
                    'date': DateFormat('d MMM').format(u.date),
                  }),
                  style: c.style(15, color: c.mute),
                ),
                if (u.totalDays > 0)
                  Text(
                    t('days_of', {
                      'days': '${u.days}',
                      'total': '${u.totalDays}',
                    }),
                    style: small,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text.rich(
                TextSpan(
                  text: rupees(u.amount),
                  style: c.style(15, weight: FontWeight.w600, figures: true),
                  children: [
                    TextSpan(
                      text: ' / ${rupees(u.fullAmount)}',
                      style: c.style(15, color: c.mute, figures: true),
                    ),
                  ],
                ),
              ),
              Text(t('l_till_today'), style: small),
            ],
          ),
        ],
      ),
    );
  }

  Widget _record(LedgerColors c, Transaction record, bool divider) {
    final done = record.isPaid || record.isExcluded;
    final date = DateFormat('dd MMM yyyy').format(record.date);
    final title = chargeTitle(record);
    return LedgerLine(
      key: ValueKey('record-${record.id}'),
      divider: divider,
      onLongPress: () => onRecordLongPress(record),
      middle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.isEmpty ? itemTitle(item, t) : title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: c.style(15, weight: FontWeight.w500),
          ),
          Text(
            record.isExcluded
                ? '${t('l_due_on', {'date': date})} · ${t('excluded_badge')}'
                : t('l_due_on', {'date': date}),
            style: c.style(12, color: c.mute),
          ),
          if (record.partPaid > 0 && !done)
            Text(
              t('pp_paid_left', {
                'paid': rupees(record.partPaid),
                'left': rupees(record.due),
              }),
              style: c.style(12, color: c.warn),
            ),
        ],
      ),
      end: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Opacity(
            opacity: done ? 0.45 : 1,
            child: Text(
              rupees(record.amount),
              style: c.style(
                15,
                weight: FontWeight.w600,
                figures: true,
                decoration: done ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
          if (!done)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onPartPay != null)
                  GestureDetector(
                    key: ValueKey('part-pay-${record.id}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onPartPay!(record),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Text(
                        t('pp_part_short'),
                        style: c.style(11, color: c.accent),
                      ),
                    ),
                  ),
                GestureDetector(
                  key: ValueKey('mark-paid-${record.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onMarkPaid(record),
                  child: Text(
                    t('l_mark_paid'),
                    style: c.style(11, color: c.mute),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// A single you gave or you got entry.
class EntrySheet extends StatelessWidget {
  final LedgerRow row;
  final Translate t;
  final VoidCallback onTogglePaid;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  /// Null when nothing is owed.
  final VoidCallback? onPartPay;
  final void Function(Payment payment)? onRemovePayment;
  final List<Payment> payments;

  /// Newest first.
  final List<AuditEvent> history;

  const EntrySheet({
    super.key,
    required this.row,
    required this.t,
    required this.onTogglePaid,
    required this.onEdit,
    required this.onDelete,
    this.onPartPay,
    this.onRemovePayment,
    this.payments = const [],
    this.history = const [],
  });

  @override
  Widget build(BuildContext context) {
    final tx = row.tx;
    final note = tx.notes ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(
          note.isEmpty ? t('no_details') : note,
          DateFormat('dd MMM yyyy, h:mm a').format(tx.date),
        ),
        SheetAmount(tx.amount, tx.type, t),
        if (payments.isNotEmpty) ...[
          SheetValue(t('pp_paid'), rupees(tx.settled)),
          SheetValue(t('pp_left'), rupees(tx.due)),
        ],
        SheetValue(
          t('balance_after'),
          '${row.balance <= -0.01 ? '−' : ''}${rupees(row.balance.abs())}',
        ),
        if (onPartPay != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: PopButton(
              key: const ValueKey('sheet-part'),
              label: t('pp_part'),
              onTap: onPartPay,
            ),
          ),
        SheetActions([
          (
            key: 'paid',
            label: t(tx.isPaid ? 'l_mark_unpaid' : 'l_mark_paid'),
            onTap: onTogglePaid,
          ),
          (key: 'edit', label: t('l_edit'), onTap: onEdit),
          (key: 'delete', label: t('l_delete'), onTap: onDelete),
        ]),
        if (payments.isNotEmpty) ...[
          LedgerHeading(t('pp_payments')),
          for (final (i, payment) in payments.indexed)
            PaymentLine(
              payment,
              t,
              divider: i > 0,
              onTap: onRemovePayment == null
                  ? null
                  : () => onRemovePayment!(payment),
            ),
        ],
        if (history.isNotEmpty) ...[
          LedgerHeading(t('au_of_this')),
          for (final event in history) HistoryLine(event, t),
        ],
      ],
    );
  }
}

/// One receipt: when it was paid and when it was entered.
class PaymentLine extends StatelessWidget {
  final Payment payment;
  final Translate t;
  final bool divider;
  final VoidCallback? onTap;

  const PaymentLine(
    this.payment,
    this.t, {
    super.key,
    this.divider = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    final format = DateFormat('d MMM yyyy, h:mm a');
    return LedgerLine(
      key: ValueKey('payment-${payment.id}'),
      divider: divider,
      onTap: onTap,
      middle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            payment.note ?? t('pp_payment'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: c.style(15, weight: FontWeight.w500),
          ),
          Text(
            t('au_paid_on', {'date': format.format(payment.paidAt)}),
            style: c.style(12, color: c.mute),
          ),
          Text(
            t('pp_recorded', {'date': format.format(payment.recordedAt)}),
            style: c.style(12, color: c.mute),
          ),
        ],
      ),
      end: Text(
        rupees(payment.amount),
        style: c.style(
          15,
          weight: FontWeight.w600,
          color: c.get,
          figures: true,
        ),
      ),
    );
  }
}

class FilterSheet extends StatelessWidget {
  final LedgerFilter selected;
  final Translate t;
  final void Function(LedgerFilter filter) onSelect;

  const FilterSheet({
    super.key,
    required this.selected,
    required this.t,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(t('l_show'), t('l_choose_entries')),
        for (final (i, option) in const [
          (LedgerFilter.all, 'l_everything'),
          (LedgerFilter.normal, 'l_normal_desc'),
          (LedgerFilter.advance, 'l_advance_desc'),
        ].indexed)
          LedgerLine(
            key: ValueKey('ledger-filter-${option.$1.name}'),
            divider: i > 0,
            onTap: () => onSelect(option.$1),
            middle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t('transaction_filter_${option.$1.name}'),
                  style: c.style(15, weight: FontWeight.w500),
                ),
                Text(t(option.$2), style: c.style(12, color: c.mute)),
              ],
            ),
            end: Text(
              option.$1 == selected ? '✓' : '',
              style: c.style(12, weight: FontWeight.w600, color: c.accent),
            ),
          ),
      ],
    );
  }
}

/// A title with two buttons: reminders and PDF export.
class ChoiceSheet extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<({String key, String label, VoidCallback onTap})> actions;

  const ChoiceSheet({
    super.key,
    required this.title,
    required this.subtitle,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [SheetTitle(title, subtitle), SheetActions(actions)],
  );
}
