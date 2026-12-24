import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../features/ledger/ledger_screen.dart';
import '../../database/database.dart';
import '../../providers/language_provider.dart';
import '../due_charges.dart';
import 'reminder_phone.dart';
import 'reminder_plan.dart';
import 'reminder_settings.dart';

/// Set to have the home screen show only the customers needing attention.
final showAttention = ValueNotifier<bool>(false);

/// Keeps the scheduled notifications in step with the ledger while the app is
/// open, and opens the right screen when one is tapped.
class ReminderHost extends StatefulWidget {
  final Widget child;

  const ReminderHost({super.key, required this.child});

  @override
  State<ReminderHost> createState() => _ReminderHostState();
}

class _ReminderHostState extends State<ReminderHost> {
  late final AppDatabase _database;
  late final ReminderSettings _settings;
  late final LanguageProvider _language;
  StreamSubscription<void>? _changes;
  AppLifecycleListener? _lifecycle;
  Timer? _timer;
  bool _ready = false;
  bool _asked = false;

  /// One round of scheduling at a time.
  Future<void> _last = Future.value();

  @override
  void initState() {
    super.initState();
    if (!ReminderPhone.supported) return;
    _database = context.read<AppDatabase>();
    _settings = context.read<ReminderSettings>()..addListener(_soon);
    _language = context.read<LanguageProvider>()..addListener(_soon);
    _changes = _database.tableUpdates().listen((_) => _soon());
    // The app may have been left open since before a charge fell due.
    _lifecycle = AppLifecycleListener(
      onResume: () => addDueCharges(_database).then((_) => _soon()),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    try {
      await ReminderPhone.start(_open);
      _ready = true;
      _soon();
    } catch (e, stack) {
      debugPrint('Reminders could not start: $e\n$stack');
    }
  }

  /// Waits for a burst of changes to finish.
  void _soon() {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 2), () {
      _last = _last.then((_) => _schedule());
    });
  }

  Future<void> _schedule() async {
    if (!_ready || !_settings.loaded || !mounted) return;
    try {
      final reminders = !_settings.on
          ? <Reminder>[]
          : planReminders(
              customers: await _database.getAllCustomers(),
              transactions: await _database.getAllTransactions(),
              schedules: await _database.getAllRecurringTransactions(),
              now: DateTime.now(),
              minutes: _settings.minutes,
            );
      if (reminders.isNotEmpty && !_asked) {
        _asked = true;
        await ReminderPhone.allow();
      }
      await ReminderPhone.schedule(reminders, _language.locale.languageCode);
    } catch (e, stack) {
      debugPrint('Reminders could not be scheduled: $e\n$stack');
    }
  }

  Future<void> _open(String payload) async {
    if (!mounted) return;
    // So that what the reminder is about is there to be seen.
    await addDueCharges(_database);
    if (!mounted) return;
    final navigator = Navigator.of(context);
    navigator.popUntil((route) => route.isFirst);
    if (!payload.startsWith(customerPayload)) {
      showAttention.value = true;
      return;
    }
    final id = payload.substring(customerPayload.length);
    final customers = await _database.getAllCustomers();
    final customer = customers.where((c) => c.id == id).firstOrNull;
    if (customer == null || !mounted) return;
    await navigator.push(
      MaterialPageRoute(builder: (_) => LedgerScreen(customer: customer)),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _changes?.cancel();
    _lifecycle?.dispose();
    if (ReminderPhone.supported) {
      _settings.removeListener(_soon);
      _language.removeListener(_soon);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
