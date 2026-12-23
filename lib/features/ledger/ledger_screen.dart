import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/database/database.dart';
import 'package:drift/drift.dart' as drift;
import 'package:uuid/uuid.dart';
import 'package:intl/intl.dart';
import '../../core/providers/language_provider.dart';

import '../../core/localization/translations.dart';
import '../../core/services/communication_service.dart';
import '../../core/services/recurring_service.dart';
import '../../core/services/accrual.dart';
import '../../core/services/interest_service.dart';
import '../../core/services/pdf_service.dart';
import '../../core/models/pdf_config.dart';
import '../customers/add_customer_dialog.dart';
import 'pdf_config_dialog.dart';
import 'ledger_model.dart';
import 'ledger_sheets.dart';
import 'ledger_style.dart';
import 'ledger_view.dart';
import 'package:printing/printing.dart';

class LedgerScreen extends StatefulWidget {
  final Customer customer;

  const LedgerScreen({super.key, required this.customer});

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  late Customer _currentCustomer;
  LedgerFilter _filter = LedgerFilter.all;

  @override
  void initState() {
    super.initState();
    _currentCustomer = widget.customer;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _recalculateBalance(Provider.of<AppDatabase>(context, listen: false));
    });
  }

  /// Follows the customer's entries and recurring schedules.
  Widget _live(Widget Function(BuildContext, LedgerData?) builder) {
    final database = Provider.of<AppDatabase>(context, listen: false);
    return _LedgerStreams(
      database: database,
      customerId: _currentCustomer.id,
      builder: builder,
    );
  }

  @override
  Widget build(BuildContext context) {
    final language = Provider.of<LanguageProvider>(context).locale.languageCode;
    String t(String key, [Map<String, String> values = const {}]) {
      var text = AppTranslations.get(language, key);
      for (final MapEntry(:key, :value) in values.entries) {
        text = text.replaceAll('{$key}', value);
      }
      return text;
    }

    final database = Provider.of<AppDatabase>(context, listen: false);
    return _live((context, data) {
      if (data == null) {
        return Scaffold(
          backgroundColor: LedgerColors.of(context).bg,
          body: const Center(child: CircularProgressIndicator()),
        );
      }
      return LedgerView(
        name: _currentCustomer.name,
        data: data,
        filter: _filter,
        t: t,
        onBack: () => Navigator.maybePop(context),
        onRemind: data.total >= 0.01 ? () => _showReminderSheet(t, data) : null,
        onExport: () => _showExportSheet(database, t),
        onSummary: () => _showDetails(t, null),
        onFilter: () => _showFilterSheet(t),
        onGave: () => _showAddTransactionDialog(this.context, database, 'GAVE'),
        onGot: () => _showAddTransactionDialog(this.context, database, 'GOT'),
        onRow: (row) => _showDetails(t, row.tx.id),
        onRowLongPress: (row) =>
            _showTransactionOptions(this.context, database, row.tx),
      );
    });
  }

  void _showFilterSheet(Translate t) {
    showLedgerSheet(
      context,
      (sheet) => FilterSheet(
        selected: _filter,
        t: t,
        onSelect: (filter) {
          Navigator.pop(sheet);
          setState(() => _filter = filter);
        },
      ),
    );
  }

  void _showReminderSheet(Translate t, LedgerData data) {
    void send(BuildContext sheet, bool isWhatsApp) {
      Navigator.pop(sheet);
      _handleReminder(context, isWhatsApp: isWhatsApp);
    }

    showLedgerSheet(
      context,
      (sheet) => ChoiceSheet(
        title: t('l_send_reminder'),
        subtitle: t('l_to_get', {'amount': rupees(data.total)}),
        actions: [
          (key: 'whatsapp', label: 'WhatsApp', onTap: () => send(sheet, true)),
          (key: 'sms', label: 'SMS', onTap: () => send(sheet, false)),
        ],
      ),
    );
  }

  void _showExportSheet(AppDatabase database, Translate t) {
    showLedgerSheet(
      context,
      (sheet) => ChoiceSheet(
        title: t('l_export_pdf'),
        subtitle: t('l_choose_statement'),
        actions: [
          (
            key: 'statement',
            label: t('l_full_statement'),
            onTap: () async {
              Navigator.pop(sheet);
              // The full statement still asks for its date range.
              final config = await showDialog<PdfConfig>(
                context: context,
                builder: (context) =>
                    const PdfConfigDialog(statementOnly: true),
              );
              if (config != null && mounted) {
                await _handlePdfExport(context, database, config);
              }
            },
          ),
          (
            key: 'request',
            label: t('l_payment_request'),
            onTap: () {
              Navigator.pop(sheet);
              _handlePdfExport(
                context,
                database,
                PdfConfig(type: StatementType.paymentRequest),
              );
            },
          ),
        ],
      ),
    );
  }

  /// The balance breakdown, or one entry when [id] is given. A loan picked in
  /// the breakdown opens in the same sheet.
  void _showDetails(Translate t, String? id) {
    final database = Provider.of<AppDatabase>(context, listen: false);
    var shown = id;
    showLedgerSheet(
      context,
      (sheet) => StatefulBuilder(
        builder: (context, setSheet) => _live((context, data) {
          if (data == null) return const SizedBox(height: 120);
          final selected = shown;
          if (selected == null) {
            return SummarySheet(
              data: data,
              t: t,
              onItem: (id) => setSheet(() => shown = id),
            );
          }
          final row = data.row(selected);
          if (row == null) {
            // Deleted while open.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (sheet.mounted && ModalRoute.of(sheet)?.isCurrent == true) {
                Navigator.pop(sheet);
              }
            });
            return const SizedBox(height: 120);
          }
          final tx = row.tx;
          void edit() => _showAddTransactionDialog(
            this.context,
            database,
            tx.type,
            existingTransaction: tx,
          );
          void delete() => _showDeleteConfirmation(this.context, database, tx);

          final item = row.item;
          if (item == null) {
            return EntrySheet(
              row: row,
              t: t,
              onTogglePaid: () => _setPaid(database, tx, !tx.isPaid),
              onEdit: edit,
              onDelete: delete,
            );
          }
          final schedule = item.schedule;
          final VoidCallback? stop = item.isRecurring
              ? (schedule == null
                    ? null
                    : () => _toggleRecurring(database, schedule))
              : ((tx.interestRate ?? 0) > 0
                    ? () => _toggleInterest(database, tx)
                    : null);
          return ItemSheet(
            item: item,
            t: t,
            onMarkPaid: (record) => _setPaid(database, record, true),
            onRecordLongPress: (record) =>
                _showTransactionOptions(this.context, database, record),
            onStop: stop,
            onEdit: edit,
            onDelete: delete,
          );
        }),
      ),
    );
  }

  Future<void> _setPaid(
    AppDatabase database,
    Transaction record,
    bool paid,
  ) async {
    await database.updateTransaction(record.copyWith(isPaid: paid));
    await _recalculateBalance(database);
  }

  Future<void> _handleReminder(
    BuildContext context, {
    required bool isWhatsApp,
  }) async {
    if (_currentCustomer.phoneNumber.trim().isEmpty) {
      await showDialog(
        context: context,
        builder: (context) => AddCustomerDialog(customer: _currentCustomer),
      );
      // Refresh customr data
      if (context.mounted) {
        final db = Provider.of<AppDatabase>(context, listen: false);
        final updated = await db.getCustomerById(_currentCustomer.id);
        if (updated != null) {
          setState(() {
            _currentCustomer = updated;
          });
          if (updated.phoneNumber.trim().isEmpty) return;
        } else {
          return;
        }
      } else {
        return;
      }
    }

    final balance = _currentCustomer.currentBalance;
    final absBalance = balance.abs();
    final formatter = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 0,
    );
    final amountStr = formatter.format(absBalance);

    final prefs = await SharedPreferences.getInstance();
    String template;

    if (balance > 0) {
      // You will get (Credit)
      template =
          prefs.getString('template_credit') ??
          "Hello {name}, your pending balance is {amount}. Please pay at your earliest convenience.";
    } else {
      // You will give (Debit - unusual to remind but valid)
      template =
          prefs.getString('template_debit') ??
          "Hello {name}, I have a credit of {amount} with you.";
    }

    final message = template
        .replaceAll('{name}', _currentCustomer.name)
        .replaceAll('{amount}', amountStr);

    try {
      bool sent;
      if (isWhatsApp) {
        sent = await CommunicationService.sendWhatsAppReminder(
          _currentCustomer.phoneNumber,
          message,
        );
      } else {
        sent = await CommunicationService.sendSmsReminder(
          _currentCustomer.phoneNumber,
          message,
        );
      }

      if (!sent && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${isWhatsApp ? "WhatsApp" : "SMS"} could not be launched.',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
  }

  Future<void> _handlePdfExport(
    BuildContext context,
    AppDatabase database,
    PdfConfig config,
  ) async {
    // Show loading indicator
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );

    try {
      // Get all transactions for the customer
      final transactions = await database.getTransactionsForCustomer(
        _currentCustomer.id,
      );

      final recurringRules = (await database.getAllRecurringTransactions())
          .where((r) => r.customerId == _currentCustomer.id)
          .toList();

      // Generate PDF
      final pdfBytes = await PdfService.generateCustomerReport(
        customer: _currentCustomer,
        transactions: transactions,
        recurringRules: recurringRules,
        config: config,
      );

      // Save PDF to bytes
      // final pdfBytes = await pdf.save(); // Removed as service now returns bytes directly

      // Close loading dialog
      if (context.mounted) {
        Navigator.pop(context);
      }

      // Generate filename
      final dateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final label = config.type == StatementType.paymentRequest
          ? 'PaymentRequest'
          : 'Statement';
      final filename = '${_currentCustomer.name}_${label}_$dateStr.pdf';

      // Share PDF using native share sheet
      await Printing.sharePdf(bytes: pdfBytes, filename: filename);

      // Show success message
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('PDF generated successfully!'),
            backgroundColor: Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      // Close loading dialog if still open
      if (context.mounted) {
        Navigator.pop(context);
      }

      // Show error message
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error generating PDF: $e'),
            backgroundColor: const Color(0xFFEF4444),
          ),
        );
      }
    }
  }

  Future<void> _showTransactionOptions(
    BuildContext context,
    AppDatabase database,
    Transaction tx,
  ) async {
    final schedule = tx.isRecurringParent
        ? await (database.select(database.recurringTransactions)
                ..where((r) => r.linkedTransactionId.equals(tx.id)))
              .getSingleOrNull()
        : null;
    if (!context.mounted) return;
    final isLoan = tx.interestRate != null && tx.interestRate! > 0;

    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xFF4B5563)
                    : const Color(0xFFE5E7EB),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 8),
            if (isLoan || schedule != null)
              ListTile(
                leading: Icon(
                  (isLoan ? tx.interestStoppedAt != null : !schedule!.isActive)
                      ? Icons.play_circle_outline
                      : Icons.stop_circle_outlined,
                  color: const Color(0xFFF59E0B),
                ),
                title: Text(
                  AppTranslations.get(
                    Provider.of<LanguageProvider>(context).locale.languageCode,
                    isLoan
                        ? (tx.interestStoppedAt != null
                              ? 'resume_interest'
                              : 'stop_interest')
                        : (schedule!.isActive
                              ? 'stop_recurring'
                              : 'resume_recurring'),
                  ),
                  style: const TextStyle(
                    fontWeight: FontWeight.w500,
                    fontSize: 16,
                  ),
                ),
                onTap: () {
                  Navigator.pop(context);
                  if (isLoan) {
                    _toggleInterest(database, tx);
                  } else {
                    _toggleRecurring(database, schedule!);
                  }
                },
              ),
            ListTile(
              leading: Icon(
                Icons.edit_outlined,
                color: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xFF9CA3AF)
                    : const Color(0xFF374151),
              ),
              title: Text(
                AppTranslations.get(
                  Provider.of<LanguageProvider>(context).locale.languageCode,
                  'edit_transaction',
                ),
                style: TextStyle(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? Colors.white
                      : const Color(0xFF111827),
                  fontWeight: FontWeight.w500,
                  fontSize: 16,
                ),
              ),
              onTap: () {
                Navigator.pop(context);
                _showAddTransactionDialog(
                  context,
                  database,
                  tx.type,
                  existingTransaction: tx,
                );
              },
            ),
            if (!tx.isRecurringParent &&
                !(tx.interestRate != null && tx.interestRate! > 0))
              ListTile(
                leading: Icon(
                  tx.isPaid ? Icons.undo : Icons.check_circle_outline,
                  color: const Color(0xFF10B981),
                ),
                title: Text(
                  AppTranslations.get(
                    Provider.of<LanguageProvider>(context).locale.languageCode,
                    tx.isPaid ? 'mark_as_unpaid' : 'mark_as_paid',
                  ),
                  style: TextStyle(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? Colors.white
                        : const Color(0xFF111827),
                    fontWeight: FontWeight.w500,
                    fontSize: 16,
                  ),
                ),
                onTap: () async {
                  Navigator.pop(context);
                  await database.updateTransaction(
                    tx.copyWith(isPaid: !tx.isPaid),
                  );
                  await _recalculateBalance(database);
                },
              ),
            if (!tx.isRecurringParent)
              ListTile(
                leading: Icon(
                  tx.isExcluded
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  color: const Color(0xFFF59E0B),
                ),
                title: Text(
                  AppTranslations.get(
                    Provider.of<LanguageProvider>(context).locale.languageCode,
                    tx.isExcluded
                        ? 'include_in_summary'
                        : 'exclude_from_summary',
                  ),
                  style: TextStyle(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? Colors.white
                        : const Color(0xFF111827),
                    fontWeight: FontWeight.w500,
                    fontSize: 16,
                  ),
                ),
                onTap: () async {
                  Navigator.pop(context);
                  await database.updateTransaction(
                    tx.copyWith(isExcluded: !tx.isExcluded),
                  );
                  await _recalculateBalance(database);
                },
              ),
            ListTile(
              leading: const Icon(
                Icons.delete_outline,
                color: Color(0xFFEF4444),
              ),
              title: Text(
                AppTranslations.get(
                  Provider.of<LanguageProvider>(context).locale.languageCode,
                  'delete_transaction',
                ),
                style: const TextStyle(
                  color: Color(0xFFEF4444),
                  fontWeight: FontWeight.w500,
                  fontSize: 16,
                ),
              ),
              onTap: () {
                Navigator.pop(context);
                _showDeleteConfirmation(context, database, tx);
              },
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  String _text(String key) => AppTranslations.get(
    Provider.of<LanguageProvider>(context, listen: false).locale.languageCode,
    key,
  );

  /// How to turn interest off: false stops it, true removes it, null cancels.
  Future<bool?> _askTurnOffInterest(BuildContext context) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_text('turn_off_interest_title')),
        content: Text(_text('turn_off_interest_msg')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(_text('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFEF4444),
            ),
            child: Text(_text('remove_interest')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_text('stop_interest')),
          ),
        ],
      ),
    );
  }

  /// Confirms stopping. True adds the amount built up so far, false stops
  /// without it, null cancels.
  Future<bool?> _askStop(String titleKey, String messageKey, Accrual? part) {
    final amount = part == null ? '' : _rupees(part.amount);
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_text(titleKey)),
        content: Text(
          part == null
              ? _text(messageKey)
              : '${_text(messageKey)}\n\n'
                    '${_text('accrued_till_today')}: $amount '
                    '(${_daysOf(part)})',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(_text('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFEF4444),
            ),
            child: Text(
              _text(part == null ? 'stop_action' : 'stop_without_amount'),
            ),
          ),
          if (part != null)
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(_text('add_and_stop').replaceAll('{amount}', amount)),
            ),
        ],
      ),
    );
  }

  String _rupees(double amount) => NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: amount == amount.roundToDouble() ? 0 : 2,
  ).format(amount);

  String _daysOf(Accrual part) => _text('days_of')
      .replaceAll('{days}', '${part.days}')
      .replaceAll('{total}', '${part.totalDays}');

  Future<void> _toggleInterest(AppDatabase database, Transaction loan) async {
    final service = InterestService(database);
    if (loan.interestStoppedAt != null) {
      await service.resumeInterest(loan);
    } else {
      final part = interestAccrual(loan, await service.interestEntriesOf(loan));
      if (!mounted) return;
      final add = await _askStop('stop_interest', 'stop_interest_msg', part);
      if (add == null) return;
      await service.stopInterest(loan, addAccrued: add);
    }
    await _recalculateBalance(database);
    if (mounted) setState(() {});
  }

  Future<void> _toggleRecurring(
    AppDatabase database,
    RecurringTransaction schedule,
  ) async {
    if (!schedule.isActive) {
      await RecurringService.resume(database, schedule.id);
    } else {
      final add = await _askStop(
        'stop_recurring',
        'stop_recurring_msg',
        recurringAccrual(schedule),
      );
      if (add == null) return;
      await RecurringService.stop(database, schedule.id, addAccrued: add);
    }
    await _recalculateBalance(database);
    if (mounted) setState(() {});
  }

  void _showDeleteConfirmation(
    BuildContext context,
    AppDatabase database,
    Transaction tx,
  ) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          AppTranslations.get(
            Provider.of<LanguageProvider>(
              context,
              listen: false,
            ).locale.languageCode,
            'delete_transaction_title',
          ),
        ),
        content: Text(
          AppTranslations.get(
            Provider.of<LanguageProvider>(
              context,
              listen: false,
            ).locale.languageCode,
            'delete_transaction_msg',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              AppTranslations.get(
                Provider.of<LanguageProvider>(
                  context,
                  listen: false,
                ).locale.languageCode,
                'cancel',
              ),
            ),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _deleteTransaction(database, tx);
            },
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFEF4444),
            ),
            child: Text(
              AppTranslations.get(
                Provider.of<LanguageProvider>(
                  context,
                  listen: false,
                ).locale.languageCode,
                'delete',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteTransaction(AppDatabase database, Transaction tx) async {
    // deleteTransactionWithChildren returns the total balance impact (parent + interest entries)
    final totalImpact = await database.deleteTransactionWithChildren(tx);
    final newBalance = _currentCustomer.currentBalance + totalImpact;

    final updatedCustomer = _currentCustomer.copyWith(
      currentBalance: newBalance,
      lastUpdated: DateTime.now(),
    );
    await database.updateCustomer(updatedCustomer);

    setState(() {
      _currentCustomer = updatedCustomer;
    });
  }

  void _showAddTransactionDialog(
    BuildContext context,
    AppDatabase database,
    String type, {
    Transaction? existingTransaction,
  }) async {
    // For recurring parent transactions, fetch the actual recurring config
    RecurringTransaction? recurringConfig;
    if (existingTransaction?.isRecurringParent == true) {
      recurringConfig =
          await (database.select(database.recurringTransactions)..where(
                (t) => t.linkedTransactionId.equals(existingTransaction!.id),
              ))
              .getSingleOrNull();
    }

    final formKey = GlobalKey<FormState>();
    // Use recurring config amount if this is a recurring parent, otherwise use transaction amount
    final amountController = TextEditingController(
      text:
          (recurringConfig?.amount ?? existingTransaction?.amount)
              ?.toStringAsFixed(0) ??
          '',
    );
    final notesController = TextEditingController(
      text: existingTransaction?.notes ?? '',
    );

    // Interest State
    bool isInterestEnabled = existingTransaction?.interestRate != null;
    final interestRateController = TextEditingController(
      text: existingTransaction?.interestRate?.toString() ?? '',
    );
    String interestPeriod =
        existingTransaction?.interestPeriod ?? 'MONTHLY'; // Default keys

    // Recurring State - initialize from existing config if editing a recurring parent
    bool isRecurring = existingTransaction?.isRecurringParent ?? false;
    String recurringFrequency = recurringConfig?.frequency ?? 'MONTHLY';
    bool isExcluded = existingTransaction?.isExcluded ?? false;

    // Allow editing recurring settings if this is a recurring parent
    // Or allow creating new recurring if this is a new transaction
    bool canMakeRecurring =
        existingTransaction == null || (existingTransaction.isRecurringParent);

    DateTime selectedDate = existingTransaction?.date ?? DateTime.now();
    TimeOfDay selectedTime = TimeOfDay.fromDateTime(selectedDate);

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            scrollable: true,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            backgroundColor: Theme.of(context).cardColor,
            title: Text(
              existingTransaction == null
                  ? (type == 'GAVE'
                        ? AppTranslations.get(
                            Provider.of<LanguageProvider>(
                              context,
                            ).locale.languageCode,
                            'add_transaction_gave',
                          )
                        : AppTranslations.get(
                            Provider.of<LanguageProvider>(
                              context,
                            ).locale.languageCode,
                            'add_transaction_got',
                          ))
                  : AppTranslations.get(
                      Provider.of<LanguageProvider>(
                        context,
                      ).locale.languageCode,
                      'edit_transaction',
                    ),
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).brightness == Brightness.dark
                    ? Colors.white
                    : const Color(0xFF111827),
              ),
            ),
            content: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: amountController,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    decoration: InputDecoration(
                      labelText: AppTranslations.get(
                        Provider.of<LanguageProvider>(
                          context,
                        ).locale.languageCode,
                        'amount_label',
                      ),
                      prefixText: '₹ ',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    keyboardType: TextInputType.number,
                    autofocus: true,
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return AppTranslations.get(
                          Provider.of<LanguageProvider>(
                            context,
                          ).locale.languageCode,
                          'amount_error',
                        );
                      }
                      final amount = double.tryParse(value);
                      if (amount == null || amount <= 0) {
                        return AppTranslations.get(
                          Provider.of<LanguageProvider>(
                            context,
                          ).locale.languageCode,
                          'amount_invalid',
                        );
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  // Date and Time Row (Reordered to be second)
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: selectedDate,
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2101),
                              builder: (context, child) {
                                return Theme(
                                  data: Theme.of(context).copyWith(
                                    colorScheme: Theme.of(context).colorScheme
                                        .copyWith(
                                          primary: const Color(0xFF4F46E5),
                                        ),
                                  ),
                                  child: child!,
                                );
                              },
                            );
                            if (picked != null) {
                              setDialogState(() {
                                selectedDate = picked;
                              });
                            }
                          },
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText: AppTranslations.get(
                                Provider.of<LanguageProvider>(
                                  context,
                                ).locale.languageCode,
                                'date_label',
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    DateFormat(
                                      'dd MMM yyyy',
                                    ).format(selectedDate),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const Icon(Icons.calendar_today, size: 18),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: InkWell(
                          onTap: () async {
                            final picked = await showTimePicker(
                              context: context,
                              initialTime: selectedTime,
                              builder: (context, child) {
                                return Theme(
                                  data: Theme.of(context).copyWith(
                                    colorScheme: Theme.of(context).colorScheme
                                        .copyWith(
                                          primary: const Color(0xFF4F46E5),
                                        ),
                                  ),
                                  child: child!,
                                );
                              },
                            );
                            if (picked != null) {
                              setDialogState(() {
                                selectedTime = picked;
                              });
                            }
                          },
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText: AppTranslations.get(
                                Provider.of<LanguageProvider>(
                                  context,
                                ).locale.languageCode,
                                'time_label',
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    selectedTime.format(context),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const Icon(Icons.access_time, size: 18),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Notes Field (Third)
                  TextFormField(
                    controller: notesController,
                    decoration: InputDecoration(
                      labelText: AppTranslations.get(
                        Provider.of<LanguageProvider>(
                          context,
                        ).locale.languageCode,
                        'notes_label',
                      ),
                      hintText: '',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Interest Section (Moved to Bottom)
                  if ((existingTransaction?.isInterestEntry ?? false) != true)
                    Container(
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF1F2937)
                            : const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              SizedBox(
                                height: 24,
                                width: 24,
                                child: Checkbox(
                                  value: isInterestEnabled,
                                  activeColor: const Color(0xFF4F46E5),
                                  onChanged: (val) {
                                    setDialogState(() {
                                      isInterestEnabled = val ?? false;
                                      if (isInterestEnabled) {
                                        isRecurring = false;
                                      }
                                    });
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                "Include Interest", // TODO: Translate
                                style: TextStyle(
                                  color:
                                      Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Colors.white
                                      : const Color(0xFF111827),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          if (isInterestEnabled) ...[
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  flex: 2,
                                  child: TextFormField(
                                    controller: interestRateController,
                                    autovalidateMode:
                                        AutovalidateMode.onUserInteraction,
                                    decoration: InputDecoration(
                                      labelText: "Rate (%)", // TODO: Translate
                                      suffixText: '%',
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      filled: true,
                                      fillColor: Theme.of(context).cardColor,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 12,
                                          ),
                                    ),
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    validator: (value) {
                                      if (!isInterestEnabled) return null;
                                      if (value == null || value.isEmpty)
                                        return "Required";
                                      return null;
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 3,
                                  child: DropdownButtonFormField<String>(
                                    isExpanded: true,
                                    value: interestPeriod,
                                    decoration: InputDecoration(
                                      labelText: "Period", // TODO: Translate
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      filled: true,
                                      fillColor: Theme.of(context).cardColor,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 12,
                                          ),
                                    ),
                                    items: const [
                                      DropdownMenuItem(
                                        value: 'MONTHLY',
                                        child: Text('Monthly'),
                                      ),
                                      DropdownMenuItem(
                                        value: 'YEARLY',
                                        child: Text('Yearly'),
                                      ),
                                      DropdownMenuItem(
                                        value: 'DAILY',
                                        child: Text('Daily'),
                                      ),
                                    ],
                                    onChanged: (val) {
                                      if (val != null) {
                                        setDialogState(
                                          () => interestPeriod = val,
                                        );
                                      }
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  // Recurring Section
                  if (canMakeRecurring) ...[
                    const SizedBox(height: 16),
                    Container(
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF1F2937)
                            : const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              SizedBox(
                                height: 24,
                                width: 24,
                                child: Checkbox(
                                  value: isRecurring,
                                  activeColor: const Color(0xFF4F46E5),
                                  onChanged: (val) {
                                    setDialogState(() {
                                      isRecurring = val ?? false;
                                      // Disable interest if recurring is on (simplicity)
                                      if (isRecurring) {
                                        isInterestEnabled = false;
                                      }
                                    });
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                AppTranslations.get(
                                  Provider.of<LanguageProvider>(
                                    context,
                                  ).locale.languageCode,
                                  'recurring_payment',
                                ),
                                style: TextStyle(
                                  color:
                                      Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Colors.white
                                      : const Color(0xFF111827),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          if (isRecurring) ...[
                            const SizedBox(height: 12),
                            DropdownButtonFormField<String>(
                              isExpanded: true,
                              value: recurringFrequency,
                              decoration: InputDecoration(
                                labelText: AppTranslations.get(
                                  Provider.of<LanguageProvider>(
                                    context,
                                  ).locale.languageCode,
                                  'frequency_label',
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                filled: true,
                                fillColor: Theme.of(context).cardColor,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 12,
                                ),
                              ),
                              items: [
                                DropdownMenuItem(
                                  value: 'DAILY',
                                  child: Text(
                                    AppTranslations.get(
                                      Provider.of<LanguageProvider>(
                                        context,
                                      ).locale.languageCode,
                                      'freq_daily',
                                    ),
                                  ),
                                ),
                                DropdownMenuItem(
                                  value: 'MONTHLY',
                                  child: Text(
                                    AppTranslations.get(
                                      Provider.of<LanguageProvider>(
                                        context,
                                      ).locale.languageCode,
                                      'freq_monthly',
                                    ),
                                  ),
                                ),
                                DropdownMenuItem(
                                  value: 'YEARLY',
                                  child: Text(
                                    AppTranslations.get(
                                      Provider.of<LanguageProvider>(
                                        context,
                                      ).locale.languageCode,
                                      'freq_yearly',
                                    ),
                                  ),
                                ),
                              ],
                              onChanged: (val) {
                                if (val != null) {
                                  setDialogState(
                                    () => recurringFrequency = val,
                                  );
                                }
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (!isRecurring) ...[
                    const SizedBox(height: 12),
                    Container(
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF1F2937)
                            : const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          AppTranslations.get(
                            Provider.of<LanguageProvider>(
                              context,
                              listen: false,
                            ).locale.languageCode,
                            'exclude_transaction_switch',
                          ),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                ? Colors.white
                                : const Color(0xFF111827),
                          ),
                        ),
                        subtitle: Text(
                          AppTranslations.get(
                            Provider.of<LanguageProvider>(
                              context,
                              listen: false,
                            ).locale.languageCode,
                            'exclude_transaction_desc',
                          ),
                          style: TextStyle(
                            fontSize: 11,
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF6B7280),
                          ),
                        ),
                        value: isExcluded,
                        onChanged: (val) {
                          setDialogState(() {
                            isExcluded = val;
                          });
                        },
                        activeThumbColor: const Color(0xFFF59E0B),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(
                  AppTranslations.get(
                    Provider.of<LanguageProvider>(context).locale.languageCode,
                    'cancel',
                  ),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: type == 'GAVE'
                      ? const Color(0xFFEF4444)
                      : const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () async {
                  if (!formKey.currentState!.validate()) return;

                  final amount = double.parse(amountController.text.trim());
                  final notes = notesController.text.trim();

                  // Interest parsing
                  double? interestRate;
                  if (isInterestEnabled) {
                    interestRate = double.tryParse(
                      interestRateController.text.trim(),
                    );
                  }

                  final finalDateTime = DateTime(
                    selectedDate.year,
                    selectedDate.month,
                    selectedDate.day,
                    selectedTime.hour,
                    selectedTime.minute,
                  );

                  if (existingTransaction != null) {
                    // Check if this is a recurring parent transaction
                    if (existingTransaction.isRecurringParent) {
                      // Update the parent transaction (keep amount as 0)
                      await database.updateTransaction(
                        existingTransaction.copyWith(
                          date: finalDateTime,
                          notes: drift.Value(notes),
                        ),
                      );

                      // Update the recurring config with the new amount and frequency
                      final config =
                          await (database.select(database.recurringTransactions)
                                ..where(
                                  (t) => t.linkedTransactionId.equals(
                                    existingTransaction.id,
                                  ),
                                ))
                              .getSingleOrNull();

                      if (config != null) {
                        await database.updateRecurringTransaction(
                          config.copyWith(
                            amount: amount,
                            type: type,
                            frequency: recurringFrequency,
                            startDate: finalDateTime,
                            note: notes,
                          ),
                        );
                      }

                      // Regenerate recurring transactions
                      await RecurringService.checkAndGenerateDueTransactions(
                        database,
                      );
                      await _recalculateBalance(database);
                    } else {
                      final service = InterestService(database);
                      final charged =
                          !isInterestEnabled &&
                          (await service.interestEntriesOf(
                            existingTransaction,
                          )).isNotEmpty;
                      if (charged) {
                        if (!context.mounted) return;
                        final remove = await _askTurnOffInterest(context);
                        if (remove == null) return;
                        var addAccrued = false;
                        final part = interestAccrual(
                          existingTransaction,
                          await service.interestEntriesOf(existingTransaction),
                        );
                        if (!remove && part != null) {
                          final add = await _askStop(
                            'stop_interest',
                            'stop_interest_msg',
                            part,
                          );
                          if (add == null) return;
                          addAccrued = add;
                        }
                        await service.turnOffInterest(
                          existingTransaction,
                          remove: remove,
                          addAccrued: addAccrued,
                        );
                        // Rate and period were settled above; save the rest.
                        final current = await database.getTransactionById(
                          existingTransaction.id,
                        );
                        if (current != null) {
                          await database.updateTransaction(
                            current.copyWith(
                              amount: amount,
                              date: finalDateTime,
                              notes: drift.Value(notes),
                              isExcluded: isExcluded,
                            ),
                          );
                        }
                      } else {
                        await database.updateTransaction(
                          existingTransaction.copyWith(
                            amount: amount,
                            date: finalDateTime,
                            notes: drift.Value(notes),
                            interestRate: drift.Value(interestRate),
                            interestPeriod: drift.Value(
                              isInterestEnabled ? interestPeriod : null,
                            ),
                            interestStoppedAt: isInterestEnabled
                                ? drift.Value(
                                    existingTransaction.interestStoppedAt,
                                  )
                                : const drift.Value(null),
                            isExcluded: isExcluded,
                          ),
                        );
                      }
                    }
                  } else {
                    if (isRecurring) {
                      final parentUuid = const Uuid().v4();
                      final recurringUuid = const Uuid().v4();

                      // 1. Create Parent "Setup" Transaction (Amount 0)
                      await database.insertTransaction(
                        TransactionsCompanion(
                          id: drift.Value(parentUuid),
                          customerId: drift.Value(_currentCustomer.id),
                          amount: const drift.Value(0.0), // Initial setup is 0
                          type: drift.Value(type),
                          date: drift.Value(finalDateTime),
                          notes: drift.Value(notes), // Main note
                          isRecurringParent: const drift.Value(true),
                          isExcluded: drift.Value(isExcluded),
                        ),
                      );

                      // 2. Create Recurring Config linked to Parent
                      await database.insertRecurringTransaction(
                        RecurringTransactionsCompanion(
                          id: drift.Value(recurringUuid),
                          customerId: drift.Value(_currentCustomer.id),
                          amount: drift.Value(
                            amount,
                          ), // Actual recurring amount
                          type: drift.Value(type),
                          frequency: drift.Value(recurringFrequency),
                          startDate: drift.Value(finalDateTime),
                          note: drift.Value(notes),
                          isActive: const drift.Value(true),
                          linkedTransactionId: drift.Value(parentUuid),
                        ),
                      );

                      // 3. Generate immediate transactions (will be children of parentUuid)
                      await RecurringService.checkAndGenerateDueTransactions(
                        database,
                      );
                    } else {
                      final uuid = const Uuid().v4();
                      await database.insertTransaction(
                        TransactionsCompanion(
                          id: drift.Value(uuid),
                          customerId: drift.Value(_currentCustomer.id),
                          amount: drift.Value(amount),
                          type: drift.Value(type),
                          date: drift.Value(finalDateTime),
                          notes: drift.Value(notes),
                          interestRate: drift.Value(interestRate),
                          interestPeriod: drift.Value(
                            isInterestEnabled ? interestPeriod : null,
                          ),
                          isExcluded: drift.Value(isExcluded),
                        ),
                      );
                    }
                  }

                  await _recalculateBalance(database);

                  if (context.mounted) {
                    Navigator.pop(context);
                  }
                },
                child: Text(
                  AppTranslations.get(
                    Provider.of<LanguageProvider>(context).locale.languageCode,
                    'save',
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _recalculateBalance(AppDatabase database) async {
    // Self-healing: Recalculate balance from all transactions to fix polarity issues
    final transactions = await database.getTransactionsForCustomer(
      _currentCustomer.id,
    );
    double newBalance = 0;
    for (final tx in transactions) {
      if (tx.isPaid || tx.isExcluded) continue;

      if (tx.type == 'GAVE') {
        newBalance += tx.amount;
      } else {
        newBalance -= tx.amount;
      }
    }

    // Update only if difference is significant (floating point safe check)
    if ((newBalance - _currentCustomer.currentBalance).abs() > 0.01) {
      final updatedCustomer = _currentCustomer.copyWith(
        currentBalance: newBalance,
        lastUpdated: DateTime.now(),
      );
      await database.updateCustomer(updatedCustomer);
      if (mounted) {
        setState(() {
          _currentCustomer = updatedCustomer;
        });
      }
    }
  }
}

/// Rebuilds whenever the customer's entries or recurring schedules change.
class _LedgerStreams extends StatefulWidget {
  final AppDatabase database;
  final String customerId;
  final Widget Function(BuildContext, LedgerData?) builder;

  const _LedgerStreams({
    required this.database,
    required this.customerId,
    required this.builder,
  });

  @override
  State<_LedgerStreams> createState() => _LedgerStreamsState();
}

class _LedgerStreamsState extends State<_LedgerStreams> {
  late final Stream<List<Transaction>> _transactions = widget.database
      .watchTransactionsForCustomer(widget.customerId);
  late final Stream<List<RecurringTransaction>> _schedules =
      (widget.database.select(
        widget.database.recurringTransactions,
      )..where((r) => r.customerId.equals(widget.customerId))).watch();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Transaction>>(
      stream: _transactions,
      builder: (context, transactions) {
        if (transactions.hasError) {
          return Material(
            child: Center(
              child: SelectableText(
                'Error loading transactions: ${transactions.error}',
              ),
            ),
          );
        }
        return StreamBuilder<List<RecurringTransaction>>(
          stream: _schedules,
          builder: (context, schedules) => widget.builder(
            context,
            transactions.hasData && schedules.hasData
                ? LedgerData.build(transactions.data!, schedules.data!)
                : null,
          ),
        );
      },
    );
  }
}
