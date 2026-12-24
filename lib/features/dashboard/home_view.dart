import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/services/reminders/reminder_host.dart';
import '../../core/database/database.dart';
import '../ledger/ledger_model.dart';
import '../ledger/ledger_sheets.dart';
import '../ledger/ledger_style.dart';
import '../ledger/ledger_view.dart' show Translate;
import 'home_icons.dart';

/// Interest and recurring charges a customer still has to settle.
class CustomerAlerts {
  final int overdue;
  final int dueToday;

  const CustomerAlerts({this.overdue = 0, this.dueToday = 0});
}

enum CustomerShow { all, get, give }

enum CustomerSort { balanceHigh, balanceLow, nameAz, nameZa }

/// The home page: top bar, net balance, search and the customers.
class HomeView extends StatefulWidget {
  final List<Customer> customers;
  final Map<String, CustomerAlerts> alerts;
  final Translate t;
  final VoidCallback onSettings;
  final VoidCallback onAdd;
  final void Function(Customer customer) onOpen;
  final void Function(Customer customer) onOptions;

  const HomeView({
    super.key,
    required this.customers,
    required this.alerts,
    required this.t,
    required this.onSettings,
    required this.onAdd,
    required this.onOpen,
    required this.onOptions,
  });

  @override
  State<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<HomeView> {
  static const _fade = Duration(milliseconds: 200);
  static const _brand = Color(0xFF4F46E5);

  final _scroll = ScrollController();
  final _search = TextEditingController();
  CustomerShow _show = CustomerShow.all;
  CustomerSort _sort = CustomerSort.balanceHigh;
  bool _alertsOnly = false;

  /// The big amount has scrolled away, so the top bar shows it.
  bool _collapsed = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    // A tapped reminder asks for those needing attention.
    showAttention.addListener(_onReminder);
    if (showAttention.value) _takeReminder();
  }

  void _takeReminder() {
    showAttention.value = false;
    _alertsOnly = true;
    _show = CustomerShow.all;
    _search.clear();
  }

  void _onReminder() {
    if (showAttention.value) setState(_takeReminder);
  }

  void _onScroll() {
    final collapsed =
        widget.customers.isNotEmpty &&
        _scroll.hasClients &&
        _scroll.offset > 90;
    if (collapsed != _collapsed) setState(() => _collapsed = collapsed);
  }

  @override
  void didUpdateWidget(HomeView old) {
    super.didUpdateWidget(old);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onScroll();
    });
  }

  @override
  void dispose() {
    showAttention.removeListener(_onReminder);
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  bool _settled(Customer c) => c.currentBalance.abs() < 0.01;

  bool _needsAttention(Customer c) =>
      !c.isExcluded && widget.alerts.containsKey(c.id);

  /// Settled last, excluded above them, then the chosen order.
  int _compare(Customer a, Customer b) {
    int group(Customer c) => _settled(c) ? 2 : (c.isExcluded ? 1 : 0);
    final grouped = group(a).compareTo(group(b));
    if (grouped != 0) return grouped;

    final name = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    if (_settled(a)) return name;
    final balance = b.currentBalance.abs().compareTo(a.currentBalance.abs());
    final (first, second) = switch (_sort) {
      CustomerSort.balanceHigh => (balance, name),
      CustomerSort.balanceLow => (-balance, name),
      CustomerSort.nameAz => (name, balance),
      CustomerSort.nameZa => (-name, balance),
    };
    return first != 0 ? first : second;
  }

  List<Customer> get _shown {
    final query = _search.text.toLowerCase();
    return widget.customers
        .where(
          (c) =>
              switch (_show) {
                CustomerShow.all => true,
                CustomerShow.get => c.currentBalance >= 0.01,
                CustomerShow.give => c.currentBalance <= -0.01,
              } &&
              c.name.toLowerCase().contains(query) &&
              (!_alertsOnly || _needsAttention(c)),
        )
        .toList()
      ..sort(_compare);
  }

  /// What the customers not excluded owe you, and you owe them.
  ({double get, double give}) get _totals {
    var get = 0.0;
    var give = 0.0;
    for (final c in widget.customers.where((c) => !c.isExcluded)) {
      if (c.currentBalance > 0) {
        get += c.currentBalance;
      } else {
        give += c.currentBalance.abs();
      }
    }
    return (get: get, give: give);
  }

  Color _tone(LedgerColors c, double amount) => amount.abs() < 0.01
      ? c.mute
      : amount > 0
      ? c.get
      : c.give;

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    final inset = MediaQuery.viewPaddingOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: c.bg,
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
                      right: 20,
                      bottom: math.max(26, inset.bottom),
                      child: _addButton(),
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

  Widget _header(LedgerColors c, double top) {
    final totals = _totals;
    final net = totals.get - totals.give;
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
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _brand,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const HomeIcon(HomeIcons.logo, color: Colors.white),
          ),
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
                    widget.t('khatabook'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: c.style(17, weight: FontWeight.w600),
                  ),
                  AnimatedContainer(
                    duration: _fade,
                    curve: Curves.ease,
                    height: _collapsed ? 18 : 0,
                    width: double.infinity,
                    clipBehavior: Clip.hardEdge,
                    decoration: const BoxDecoration(),
                    child: AnimatedOpacity(
                      duration: _fade,
                      opacity: _collapsed ? 1 : 0,
                      child: widget.customers.isEmpty
                          ? null
                          : Text.rich(
                              TextSpan(
                                text: '${widget.t('h_net_balance')} ',
                                style: c.style(12, color: c.mute, height: 1.5),
                                children: [
                                  TextSpan(
                                    text: rupees(net.abs()),
                                    style: c.style(
                                      14,
                                      weight: FontWeight.w700,
                                      color: _tone(c, net),
                                      height: 1.28,
                                    ),
                                  ),
                                ],
                              ),
                              key: const ValueKey('home-mini-balance'),
                              maxLines: 1,
                              softWrap: false,
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Semantics(
            button: true,
            label: widget.t('settings_title'),
            child: LedgerTap(
              key: const ValueKey('home-settings'),
              onTap: widget.onSettings,
              radius: BorderRadius.circular(19),
              child: SizedBox(
                width: 38,
                height: 38,
                child: Center(
                  child: HomeIcon(
                    HomeIcons.settings,
                    color: c.text,
                    circle: (12, 12, 3),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(LedgerColors c) {
    final empty = widget.customers.isEmpty;
    final shown = _shown;
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: CustomScrollView(
        controller: _scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          if (empty)
            SliverToBoxAdapter(child: _welcome(c))
          else ...[
            SliverToBoxAdapter(child: _hero(c)),
            SliverPersistentHeader(
              pinned: true,
              delegate: _FindBar(color: c.bg, child: _find(c)),
            ),
            if (shown.isEmpty)
              SliverToBoxAdapter(child: _noResults(c))
            else ...[
              SliverToBoxAdapter(
                child: LedgerHeading(
                  widget.t(
                    _alertsOnly
                        ? 'h_count_attention'
                        : shown.length == 1
                        ? 'h_count_one'
                        : 'h_count_many',
                    {'count': '${shown.length}'},
                  ),
                ),
              ),
              SliverList.builder(
                itemCount: shown.length,
                itemBuilder: (context, i) => _row(c, shown[i], i > 0),
              ),
            ],
          ],
          SliverPadding(
            padding: EdgeInsets.only(
              bottom: math.max(
                96,
                MediaQuery.viewPaddingOf(context).bottom + 74,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _hero(LedgerColors c) {
    final totals = _totals;
    final net = totals.get - totals.give;
    final count = widget.customers.where(_needsAttention).length;

    Widget side(String key, double amount, Color color) => Text.rich(
      TextSpan(
        text: '${widget.t(key)} ',
        style: c.style(13, color: c.mute),
        children: [
          TextSpan(
            text: rupees(amount),
            style: c.style(
              13,
              weight: FontWeight.w600,
              color: color,
              figures: true,
            ),
          ),
        ],
      ),
    );

    return AnimatedOpacity(
      opacity: _collapsed ? 0 : 1,
      duration: _fade,
      curve: Curves.ease,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
        child: Column(
          children: [
            Text(widget.t('h_net_balance'), style: c.style(13, color: c.mute)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                rupees(net.abs()),
                key: const ValueKey('home-net'),
                style: c.style(
                  42,
                  weight: FontWeight.w700,
                  color: _tone(c, net),
                  spacing: -1.5,
                  figures: true,
                ),
              ),
            ),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 18,
              children: [
                side('l_youll_get', totals.get, c.get),
                side('l_youll_give', totals.give, c.give),
              ],
            ),
            if (count > 0 || _alertsOnly)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: LedgerTap(
                  key: const ValueKey('home-alert'),
                  onTap: () => setState(() => _alertsOnly = !_alertsOnly),
                  color: c.soft,
                  radius: BorderRadius.circular(99),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            widget.t(
                              _alertsOnly
                                  ? 'h_showing_attention'
                                  : count == 1
                                  ? 'h_attention_one'
                                  : 'h_attention_many',
                              {'count': '$count'},
                            ),
                            style: c.style(
                              13,
                              weight: FontWeight.w600,
                              color: c.warn,
                              height: 18 / 13,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        HomeIcon(
                          HomeIcons.next,
                          color: c.warn,
                          size: 14,
                          stroke: 2.4,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _find(LedgerColors c) {
    final changed =
        _show != CustomerShow.all || _sort != CustomerSort.balanceHigh;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: c.soft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  HomeIcon(
                    HomeIcons.search,
                    color: c.mute,
                    circle: (11, 11, 7),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('home-search'),
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      style: c.style(15),
                      cursorColor: c.accent,
                      decoration: InputDecoration(
                        isCollapsed: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintText: widget.t('h_search'),
                        hintStyle: c.style(15, color: c.mute),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Semantics(
            button: true,
            label: widget.t('h_filter_title'),
            child: LedgerTap(
              key: const ValueKey('home-filter'),
              onTap: _openFilter,
              color: c.soft,
              radius: BorderRadius.circular(14),
              child: SizedBox(
                width: 42,
                height: 42,
                child: Center(
                  child: HomeIcon(
                    HomeIcons.filter,
                    color: changed ? c.accent : c.mute,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openFilter() {
    FocusScope.of(context).unfocus();
    showLedgerSheet(context, (sheet) {
      final c = LedgerColors.of(sheet);
      final t = widget.t;

      List<Widget> options<T extends Enum>(
        Map<T, String> labels,
        T selected,
        void Function(T value) select,
      ) => [
        for (final (i, entry) in labels.entries.indexed)
          LedgerLine(
            key: ValueKey('home-option-${entry.key.name}'),
            divider: i > 0,
            onTap: () {
              Navigator.pop(sheet);
              setState(() => select(entry.key));
            },
            middle: Text(
              t(entry.value),
              style: c.style(15, weight: FontWeight.w500),
            ),
            end: Text(
              entry.key == selected ? '✓' : '',
              style: c.style(12, weight: FontWeight.w600, color: c.accent),
            ),
          ),
      ];

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle(t('h_filter_title'), t('h_filter_about')),
          LedgerHeading(t('h_show')),
          ...options(
            const {
              CustomerShow.all: 'h_show_all',
              CustomerShow.get: 'l_youll_get',
              CustomerShow.give: 'l_youll_give',
            },
            _show,
            (v) => _show = v,
          ),
          LedgerHeading(t('h_sort')),
          ...options(
            const {
              CustomerSort.balanceHigh: 'h_balance_high',
              CustomerSort.balanceLow: 'h_balance_low',
              CustomerSort.nameAz: 'h_name_az',
              CustomerSort.nameZa: 'h_name_za',
            },
            _sort,
            (v) => _sort = v,
          ),
        ],
      );
    });
  }

  Widget _row(LedgerColors c, Customer customer, bool divider) {
    final balance = customer.currentBalance;
    final alerts = widget.alerts[customer.id];
    final overdue = alerts?.overdue ?? 0;
    final dueToday = alerts?.dueToday ?? 0;
    final name = customer.name;

    return LedgerLine(
      key: ValueKey('home-row-${customer.id}'),
      divider: divider,
      onTap: () => widget.onOpen(customer),
      onLongPress: () => widget.onOptions(customer),
      leading: Container(
        width: 38,
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: c.soft, shape: BoxShape.circle),
        child: Text(
          name.isEmpty ? '?' : name.characters.first.toUpperCase(),
          style: c.style(15, weight: FontWeight.w600, color: c.accent),
        ),
      ),
      middle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: c.style(15, weight: FontWeight.w500),
          ),
          Text.rich(
            TextSpan(
              text: DateFormat('d MMM yyyy').format(customer.lastUpdated),
              style: c.style(12, color: c.mute),
              children: [
                if (overdue > 0) ...[
                  const TextSpan(text: ' · '),
                  TextSpan(
                    text: widget.t('alerts_overdue_count', {
                      'count': '$overdue',
                    }),
                    style: c.style(12, color: c.give),
                  ),
                ],
                if (dueToday > 0) ...[
                  const TextSpan(text: ' · '),
                  TextSpan(
                    text: widget.t('alerts_due_today_only', {
                      'count': '$dueToday',
                    }),
                    style: c.style(12, color: c.warn),
                  ),
                ],
                if (customer.isExcluded)
                  TextSpan(text: ' · ${widget.t('h_excluded')}'),
              ],
            ),
          ),
        ],
      ),
      end: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            rupees(balance.abs()),
            style: c.style(
              15,
              weight: FontWeight.w600,
              color: _tone(c, balance),
              figures: true,
            ),
          ),
          Text(
            widget.t(
              _settled(customer)
                  ? 'h_no_due'
                  : balance > 0
                  ? 'l_youll_get'
                  : 'l_youll_give',
            ),
            style: c.style(11, color: c.mute),
          ),
        ],
      ),
    );
  }

  Widget _noResults(LedgerColors c) => Padding(
    padding: const EdgeInsets.fromLTRB(44, 60, 44, 0),
    child: Column(
      children: [
        Text(
          widget.t('h_no_results'),
          textAlign: TextAlign.center,
          style: c.style(18, weight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          widget.t('h_try_another'),
          textAlign: TextAlign.center,
          style: c.style(14, color: c.mute),
        ),
      ],
    ),
  );

  Widget _welcome(LedgerColors c) => Padding(
    padding: const EdgeInsets.fromLTRB(44, 150, 44, 0),
    child: Column(
      children: [
        Container(
          width: 76,
          height: 76,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: c.soft, shape: BoxShape.circle),
          child: HomeIcon(
            HomeIcons.addUser,
            color: c.accent,
            size: 32,
            circle: (9, 8, 4),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          widget.t('h_no_customers'),
          textAlign: TextAlign.center,
          style: c.style(18, weight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          widget.t('h_add_first'),
          textAlign: TextAlign.center,
          style: c.style(14, color: c.mute),
        ),
        const SizedBox(height: 120),
        Align(
          alignment: Alignment.centerRight,
          child: Transform.rotate(
            angle: -40 * math.pi / 180,
            child: HomeIcon(HomeIcons.down, color: c.mute),
          ),
        ),
      ],
    ),
  );

  Widget _addButton() => Semantics(
    button: true,
    label: widget.t('add_customer'),
    child: DecoratedBox(
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Color(0x44000000),
            offset: Offset(0, 8),
            blurRadius: 20,
          ),
        ],
      ),
      child: Material(
        color: _brand,
        shape: const CircleBorder(),
        child: InkWell(
          key: const ValueKey('home-add'),
          onTap: widget.onAdd,
          customBorder: const CircleBorder(),
          child: const SizedBox(
            width: 56,
            height: 56,
            child: Center(
              child: HomeIcon(
                HomeIcons.addUser,
                color: Colors.white,
                size: 24,
                circle: (9, 8, 4),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Search and filter, which stay in reach while the list scrolls.
class _FindBar extends SliverPersistentHeaderDelegate {
  final Color color;
  final Widget child;

  const _FindBar({required this.color, required this.child});

  @override
  double get minExtent => 54;

  @override
  double get maxExtent => 54;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      ColoredBox(color: color, child: child);

  @override
  bool shouldRebuild(_FindBar old) => true;
}
