import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/database/database.dart';
import '../../core/ui/page.dart';
import '../../core/ui/popups.dart';
import '../ledger/ledger_screen.dart';
import 'report_data.dart';
import 'report_view.dart';

/// Settings → Reports.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  DateRangeType _range = DateRangeType.thisYear;
  DateTime? _from, _to;

  List<Customer> _customers = const [];
  List<Transaction> _transactions = const [];
  List<RecurringTransaction> _schedules = const [];
  List<Payment> _payments = const [];
  Report? _report;
  bool _failed = false;

  /// Only the answer to the latest request is shown.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    // The skeleton is on screen before any work starts.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    final database = Provider.of<AppDatabase>(context, listen: false);
    try {
      final customers = await database.getAllCustomers();
      final transactions = await database.getAllTransactions();
      final schedules = await database.getAllRecurringTransactions();
      _payments = await database.getAllPayments();
      _customers = customers;
      _transactions = transactions;
      _schedules = schedules;
      await _work();
    } catch (e, stack) {
      debugPrint('Reports: could not load: $e\n$stack');
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Works out the figures away from the UI thread (the web has only one).
  Future<void> _work() async {
    final request = ++_request;
    final report = await compute(
      buildReport,
      ReportInput(
        customers: _customers,
        transactions: _transactions,
        schedules: _schedules,
        payments: _payments,
        range: _range,
        customStart: _from,
        customEnd: _to,
        now: DateTime.now(),
      ),
    );
    if (mounted && request == _request) {
      setState(() {
        _report = report;
        _failed = false;
      });
    }
  }

  static const _labels = {
    DateRangeType.today: 'today',
    DateRangeType.thisWeek: 'this_week',
    DateRangeType.thisMonth: 'this_month',
    DateRangeType.last30Days: 'last_30_days',
    DateRangeType.last3Months: 'r_3_months',
    DateRangeType.last6Months: 'r_6_months',
    DateRangeType.thisYear: 'r_this_year',
    DateRangeType.allTime: 'all_time',
    DateRangeType.custom: 'r_custom',
  };

  String get _period {
    if (_range != DateRangeType.custom) {
      return popText(context, _labels[_range]!);
    }
    final format = DateFormat('d MMM yy');
    return '${format.format(_from!)} – ${format.format(_to!)}';
  }

  Future<void> _pickPeriod() async {
    final picked = await pickFromList<DateRangeType>(
      context,
      title: popText(context, 'date_range'),
      options: {
        for (final entry in _labels.entries)
          entry.key: (popText(context, entry.value), null),
      },
      selected: _range,
    );
    if (picked == null || !mounted) return;
    if (picked == DateRangeType.custom) {
      final now = DateTime.now();
      final from = await pickDate(
        context,
        initial: _from ?? DateTime(now.year, now.month),
        last: now,
      );
      if (from == null || !mounted) return;
      final to = await pickDate(context, initial: now, first: from, last: now);
      if (to == null || !mounted) return;
      _from = from;
      _to = to;
    }
    setState(() => _range = picked);
    await _work();
  }

  Future<void> _openCustomer(String id) async {
    final customer = _customers.where((c) => c.id == id).firstOrNull;
    if (customer == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => LedgerScreen(customer: customer)),
    );
    // Entries may have changed there.
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    final report = _report;
    return PageScaffold(
      title: popText(context, 'reports_label'),
      children: [
        if (report != null)
          ReportView(
            report: report,
            period: _period,
            onPeriod: _pickPeriod,
            onOpenCustomer: _openCustomer,
          )
        else if (_failed)
          Padding(
            padding: const EdgeInsets.all(40),
            child: Column(
              children: [
                Text(
                  popText(context, 'r_failed'),
                  textAlign: TextAlign.center,
                  style: c.style(14, color: c.mute),
                ),
                const SizedBox(height: 14),
                PopButton(
                  label: popText(context, 'r_retry'),
                  onTap: () {
                    setState(() => _failed = false);
                    _load();
                  },
                ),
              ],
            ),
          )
        else
          const ReportSkeleton(),
      ],
    );
  }
}
