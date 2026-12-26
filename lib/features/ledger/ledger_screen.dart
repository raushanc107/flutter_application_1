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
import '../../core/services/due_charges.dart';
import '../../core/services/payment_service.dart';
import 'history_view.dart';
import 'payment_sheet.dart';
import '../../core/services/recurring_service.dart';
import '../../core/services/accrual.dart';
import '../../core/services/interest_service.dart';
import '../../core/services/pdf_service.dart';
import '../../core/models/pdf_config.dart';
import '../customers/add_customer_dialog.dart';
import 'pdf_config_dialog.dart';
import 'entry_form.dart';
import '../../core/ui/popups.dart';
import 'ledger_model.dart';
import 'ledger_sheets.dart';
import 'ledger_view.dart';
import 'package:printing/printing.dart';

typedef _LedgerBuilder =
    Widget Function(BuildContext, LedgerData?, List<AuditEvent>);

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
  Widget _live(_LedgerBuilder builder) {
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
    return _live((context, data, history) {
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
        onExport: () => _showExportSheet(database),
        onHistory: history.isEmpty ? null : () => _showHistory(t, history),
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

  Future<void> _showReminderSheet(Translate t, LedgerData data) async {
    final whatsApp = await askSheet<bool>(
      context,
      title: t('p_send_reminder'),
      text: t('p_ask_for', {
        'name': _currentCustomer.name,
        'amount': _rupees(data.total.abs()),
      }),
      choices: [
        (value: true, label: 'WhatsApp', style: AskStyle.main),
        (value: false, label: 'SMS', style: AskStyle.soft),
        (value: null, label: t('p_cancel'), style: AskStyle.plain),
      ],
    );
    if (whatsApp == null || !mounted) return;
    await _handleReminder(context, isWhatsApp: whatsApp);
  }

  Future<void> _showExportSheet(AppDatabase database) async {
    final config = await showPdfSheet(context);
    if (config != null && mounted) {
      await _handlePdfExport(context, database, config);
    }
  }

  void _showDetails(Translate t, String? id) {
    final database = Provider.of<AppDatabase>(context, listen: false);
    var shown = id;
    showLedgerSheet(
      context,
      (sheet) => StatefulBuilder(
        builder: (context, setSheet) => _live((context, data, history) {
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
              payments: data.paymentsOn(tx.id),
              history: [
                for (final e in history)
                  if (e.rootId == tx.id) e,
              ],
              onPartPay: tx.due > 0 && !tx.isExcluded
                  ? () => _showPaymentSheet(t, database, tx)
                  : null,
              onRemovePayment: (p) => _confirmRemovePayment(database, p),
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
            history: [
              for (final e in history)
                if (e.rootId == tx.id) e,
            ],
            onPartPay: (record) => _showPaymentSheet(t, database, record),
            onReceive:
                !item.isRecurring &&
                    isLoanEntry(tx) &&
                    !tx.isExcluded &&
                    (tx.due > 0 || item.pending > 0)
                ? () => _showPaymentSheet(t, database, tx)
                : null,
            onRemovePayment: (p) => _confirmRemovePayment(database, p),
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
    await PaymentService(database).setPaid(record, paid);
    await _recalculateBalance(database);
  }

  Future<void> _showPaymentSheet(
    Translate t,
    AppDatabase database,
    Transaction entry,
  ) async {
    // So that interest due by now is there to be paid.
    await addDueCharges(database);
    final current = await database.getTransactionById(entry.id);
    final entries = await database.getTransactionsForCustomer(
      _currentCustomer.id,
    );
    final payments = await database.getPaymentsForCustomer(_currentCustomer.id);
    if (current == null || !mounted) return;
    await showLedgerSheet<void>(
      context,
      (_) => PaymentSheet(
        entry: current,
        entries: entries,
        payments: payments,
        t: t,
        onSave: (draft) async {
          await PaymentService(database).record(
            entryId: current.id,
            amount: draft.amount,
            paidAt: draft.paidAt,
            interestFirst: draft.interestFirst,
            waive: draft.waive,
            note: draft.note,
          );
          await _recalculateBalance(database);
          if (mounted) showToast(context, _text('pp_saved'));
        },
      ),
      framed: true,
    );
  }

  Future<void> _confirmRemovePayment(
    AppDatabase database,
    Payment payment,
  ) async {
    final remove = await askSheet<bool>(
      context,
      title: _text('pp_remove_title'),
      text: _text('pp_remove_text'),
      choices: [
        (value: true, label: _text('p_delete'), style: AskStyle.danger),
        (value: null, label: _text('p_cancel'), style: AskStyle.plain),
      ],
    );
    if (remove != true || !mounted) return;
    await PaymentService(database).remove(payment.groupId);
    await _recalculateBalance(database);
  }

  void _showHistory(Translate t, List<AuditEvent> history) {
    showLedgerSheet<void>(
      context,
      (_) => _live(
        (context, data, events) =>
            HistorySheet(events: events, name: _currentCustomer.name, t: t),
      ),
    );
  }

  Future<void> _handleReminder(
    BuildContext context, {
    required bool isWhatsApp,
  }) async {
    if (_currentCustomer.phoneNumber.trim().isEmpty) {
      await showCustomerForm(context, customer: _currentCustomer);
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
        showToast(
          context,
          '${isWhatsApp ? "WhatsApp" : "SMS"} could not be launched.',
          ToastKind.error,
        );
      }
    } catch (e) {
      if (context.mounted) {
        showToast(context, 'Error: $e', ToastKind.error);
      }
    }
  }

  Future<void> _handlePdfExport(
    BuildContext context,
    AppDatabase database,
    PdfConfig config,
  ) async {
    final done = showBusy(
      context,
      _text('p_making_pdf'),
      _text('p_few_seconds'),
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
        payments: await database.getPaymentsForCustomer(_currentCustomer.id),
        config: config,
      );

      // Save PDF to bytes
      // final pdfBytes = await pdf.save(); // Removed as service now returns bytes directly

      done();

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
        showToast(context, 'PDF generated successfully!');
      }
    } catch (e) {
      done();
      if (context.mounted) {
        showToast(context, 'Error generating PDF: $e', ToastKind.error);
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
    final stopped = isLoan
        ? tx.interestStoppedAt != null
        : schedule != null && !schedule.isActive;
    final note = schedule?.note ?? tx.notes ?? '';
    final amount = schedule?.amount ?? tx.amount;

    MenuChoice choice(
      String key,
      String icon,
      String label,
      VoidCallback onTap, {
      (double, double, double)? circle,
      bool danger = false,
    }) => (
      key: key,
      icon: icon,
      circle: circle,
      label: label,
      danger: danger,
      onTap: onTap,
    );

    await showMenuSheet(
      context,
      title: note.isEmpty ? _text('no_details') : note,
      about:
          '${DateFormat('d MMM yyyy').format(tx.date)} · '
          '${_text(tx.type == 'GAVE' ? 'l_you_gave' : 'l_you_got')} '
          '${_rupees(amount)}',
      choices: [
        if (!tx.isRecurringParent && !tx.isExcluded && (isLoan || tx.due > 0))
          choice(
            'part',
            PopIcons.check,
            _text(isLoan ? 'pp_receive' : 'pp_part'),
            () => _showPaymentSheet(_translate, database, tx),
          ),
        if (isLoan || schedule != null)
          choice(
            'stop',
            stopped ? PopIcons.play : PopIcons.stop,
            _text(
              isLoan
                  ? (stopped ? 'resume_interest' : 'stop_interest')
                  : (stopped ? 'resume_recurring' : 'stop_recurring'),
            ),
            () => isLoan
                ? _toggleInterest(database, tx)
                : _toggleRecurring(database, schedule!),
            circle: (12, 12, 9),
          ),
        choice(
          'edit',
          PopIcons.edit,
          _text('l_edit'),
          () => _showAddTransactionDialog(
            this.context,
            database,
            tx.type,
            existingTransaction: tx,
          ),
        ),
        if (!tx.isRecurringParent && !isLoan)
          choice(
            'paid',
            PopIcons.check,
            _text(tx.isPaid ? 'l_mark_unpaid' : 'l_mark_paid'),
            () => _setPaid(database, tx, !tx.isPaid),
          ),
        if (!tx.isRecurringParent)
          choice(
            'exclude',
            tx.isExcluded ? PopIcons.show : PopIcons.hide,
            _text(tx.isExcluded ? 'p_include' : 'p_exclude'),
            () async {
              await database.updateTransaction(
                tx.copyWith(isExcluded: !tx.isExcluded),
              );
              await _recalculateBalance(database);
            },
          ),
        choice(
          'delete',
          PopIcons.trash,
          _text('l_delete'),
          () => _showDeleteConfirmation(this.context, database, tx),
          danger: true,
        ),
      ],
    );
  }

  String _translate(String key, [Map<String, String> values = const {}]) {
    var text = _text(key);
    for (final entry in values.entries) {
      text = text.replaceAll('{${entry.key}}', entry.value);
    }
    return text;
  }

  String _text(String key) => AppTranslations.get(
    Provider.of<LanguageProvider>(context, listen: false).locale.languageCode,
    key,
  );

  /// How to turn interest off: false stops it, true removes it, null cancels.
  Future<bool?> _askTurnOffInterest() => askSheet<bool>(
    context,
    title: _text('turn_off_interest_title'),
    text: _text('p_turn_off_text'),
    choices: [
      (value: false, label: _text('stop_interest'), style: AskStyle.main),
      (value: true, label: _text('remove_interest'), style: AskStyle.danger),
      (value: null, label: _text('p_cancel'), style: AskStyle.plain),
    ],
  );

  /// Confirms stopping. True adds the amount built up so far, false stops
  /// without it, null cancels.
  Future<bool?> _askStop(String titleKey, String textKey, Accrual? part) {
    final amount = part == null ? '' : _rupees(part.amount);
    return askSheet<bool>(
      context,
      title: _text(titleKey),
      text: _text(textKey),
      value: part == null
          ? null
          : ('${_text('accrued_till_today')} · ${_daysOf(part)}', amount),
      choices: [
        if (part != null)
          (
            value: true,
            label: _text('add_and_stop').replaceAll('{amount}', amount),
            style: AskStyle.main,
          ),
        (
          value: false,
          label: _text(part == null ? 'stop_action' : 'stop_without_amount'),
          style: AskStyle.danger,
        ),
        (value: null, label: _text('p_cancel'), style: AskStyle.plain),
      ],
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
      final part = interestAccrual(
        loan,
        await service.interestEntriesOf(loan),
        payments: await database.getPaymentsForCustomer(loan.customerId),
      );
      if (!mounted) return;
      final add = await _askStop('stop_interest', 'p_stop_interest_text', part);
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
        'p_stop_recurring_text',
        recurringAccrual(schedule),
      );
      if (add == null) return;
      await RecurringService.stop(database, schedule.id, addAccrued: add);
    }
    await _recalculateBalance(database);
    if (mounted) setState(() {});
  }

  Future<void> _showDeleteConfirmation(
    BuildContext context,
    AppDatabase database,
    Transaction tx,
  ) async {
    // Deleting a loan or recurring payment takes its charges with it.
    final hasCharges =
        tx.isRecurringParent ||
        (tx.interestRate != null && tx.interestRate! > 0);
    final delete = await askSheet<bool>(
      context,
      title: _text('p_delete_entry'),
      text: _text(
        hasCharges ? 'delete_transaction_msg' : 'p_delete_entry_text',
      ),
      choices: [
        (value: true, label: _text('p_delete'), style: AskStyle.danger),
        (value: null, label: _text('p_cancel'), style: AskStyle.plain),
      ],
    );
    if (delete == true && mounted) await _deleteTransaction(database, tx);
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

    if (!context.mounted) return;
    await showLedgerSheet<void>(
      context,
      (_) => EntryForm(
        type: type,
        existing: existingTransaction,
        schedule: recurringConfig,
        onSave: (draft) async {
          final amount = draft.amount;
          final notes = draft.notes;
          final finalDateTime = draft.date;
          final isInterestEnabled = draft.interest;
          final interestRate = draft.rate;
          final interestPeriod = draft.period;
          final isRecurring = draft.recurring;
          final recurringFrequency = draft.frequency;
          final isExcluded = draft.excluded;

          // What has been paid cannot exceed what the entry is for.
          if (existingTransaction != null &&
              !existingTransaction.isRecurringParent &&
              amount < existingTransaction.partPaid - 0.005) {
            showToast(
              this.context,
              _translate('pp_below_paid', {
                'amount': _rupees(existingTransaction.partPaid),
              }),
              ToastKind.error,
            );
            return false;
          }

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
                  await (database.select(database.recurringTransactions)..where(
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
              await RecurringService.checkAndGenerateDueTransactions(database);
              await _recalculateBalance(database);
            } else {
              final service = InterestService(database);
              final charged =
                  !isInterestEnabled &&
                  (await service.interestEntriesOf(
                    existingTransaction,
                  )).isNotEmpty;
              if (charged) {
                if (!mounted) return false;
                final remove = await _askTurnOffInterest();
                if (remove == null) return false;
                var addAccrued = false;
                final part = interestAccrual(
                  existingTransaction,
                  await service.interestEntriesOf(existingTransaction),
                  payments: await database.getPaymentsForCustomer(
                    existingTransaction.customerId,
                  ),
                );
                if (!remove && part != null) {
                  final add = await _askStop(
                    'stop_interest',
                    'p_stop_interest_text',
                    part,
                  );
                  if (add == null) return false;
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
                        ? drift.Value(existingTransaction.interestStoppedAt)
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
                  amount: drift.Value(amount), // Actual recurring amount
                  type: drift.Value(type),
                  frequency: drift.Value(recurringFrequency),
                  startDate: drift.Value(finalDateTime),
                  note: drift.Value(notes),
                  isActive: const drift.Value(true),
                  linkedTransactionId: drift.Value(parentUuid),
                ),
              );

              // 3. Generate immediate transactions (will be children of parentUuid)
              await RecurringService.checkAndGenerateDueTransactions(database);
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
          return true;
        },
      ),
      framed: true,
    );
  }

  Future<void> _recalculateBalance(AppDatabase database) async {
    // Self-healing: Recalculate balance from all transactions to fix polarity issues
    final transactions = await database.getTransactionsForCustomer(
      _currentCustomer.id,
    );
    double newBalance = 0;
    for (final tx in transactions) {
      if (tx.isExcluded) continue;

      if (tx.type == 'GAVE') {
        newBalance += tx.due;
      } else {
        newBalance -= tx.due;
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
  final _LedgerBuilder builder;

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
  late final Stream<List<Payment>> _payments = widget.database
      .watchPaymentsForCustomer(widget.customerId);
  late final Stream<List<AuditEvent>> _history = widget.database.watchHistory(
    widget.customerId,
  );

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
          builder: (context, schedules) => StreamBuilder<List<Payment>>(
            stream: _payments,
            builder: (context, payments) => StreamBuilder<List<AuditEvent>>(
              stream: _history,
              builder: (context, history) => widget.builder(
                context,
                transactions.hasData && schedules.hasData && payments.hasData
                    ? LedgerData.build(
                        transactions.data!,
                        schedules.data!,
                        payments.data!,
                      )
                    : null,
                history.data ?? const [],
              ),
            ),
          ),
        );
      },
    );
  }
}
