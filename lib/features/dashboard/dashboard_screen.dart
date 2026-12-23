import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/database/database.dart';
import '../../core/localization/translations.dart';
import '../../core/providers/language_provider.dart';
import '../customers/add_customer_dialog.dart';
import '../ledger/ledger_screen.dart';
import '../ledger/ledger_sheets.dart';
import '../settings/components/language_selection_dialog.dart';
import '../settings/settings_screen.dart';
import 'home_view.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  @override
  void initState() {
    super.initState();
    _checkFirstLaunch();
  }

  Future<void> _checkFirstLaunch() async {
    final prefs = await SharedPreferences.getInstance();
    final isFirstLaunch = prefs.getBool('is_first_launch') ?? true;

    if (isFirstLaunch) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (context) =>
              const LanguageSelectionDialog(isFirstLaunch: true),
        );
        prefs.setBool('is_first_launch', false);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final database = Provider.of<AppDatabase>(context);
    final language = Provider.of<LanguageProvider>(context).locale.languageCode;
    String t(String key, [Map<String, String> values = const {}]) {
      var text = AppTranslations.get(language, key);
      for (final entry in values.entries) {
        text = text.replaceAll('{${entry.key}}', entry.value);
      }
      return text;
    }

    Widget waiting(Object? error) => Scaffold(
      body: Center(
        child: error == null
            ? const CircularProgressIndicator()
            : Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Error loading customers: $error',
                  style: const TextStyle(color: Color(0xFFEF4444)),
                ),
              ),
      ),
    );

    return StreamBuilder<List<Transaction>>(
      stream: database.watchAllTransactions(),
      builder: (context, transactions) => StreamBuilder<List<Customer>>(
        stream: database.watchAllCustomers(),
        builder: (context, customers) {
          final error = transactions.error ?? customers.error;
          if (error != null || !transactions.hasData || !customers.hasData) {
            return waiting(error);
          }
          return HomeView(
            customers: customers.data!,
            alerts: _getCustomerAlerts(transactions.data!),
            t: t,
            onSettings: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const SettingsScreen()),
            ),
            onAdd: () => showDialog(
              context: context,
              builder: (context) => const AddCustomerDialog(),
            ),
            onOpen: (customer) => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => LedgerScreen(customer: customer),
              ),
            ),
            onOptions: (customer) =>
                _showCustomerOptions(database, customer, t),
          );
        },
      ),
    );
  }

  void _showCustomerOptions(
    AppDatabase database,
    Customer customer,
    String Function(String key) t,
  ) {
    FocusScope.of(context).unfocus();
    showLedgerSheet(context, (sheet) {
      void close(VoidCallback then) {
        Navigator.pop(sheet);
        then();
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle(
            customer.name,
            customer.phoneNumber.isNotEmpty
                ? customer.phoneNumber
                : t('no_phone_number'),
          ),
          SheetActions(danger: 'delete', [
            (
              key: 'edit',
              label: t('l_edit'),
              onTap: () => close(
                () => showDialog(
                  context: context,
                  builder: (context) => AddCustomerDialog(customer: customer),
                ),
              ),
            ),
            (
              key: 'exclude',
              label: t(customer.isExcluded ? 'h_include' : 'h_exclude'),
              onTap: () => close(
                () => database.updateCustomer(
                  customer.copyWith(
                    isExcluded: !customer.isExcluded,
                    lastUpdated: DateTime.now(),
                  ),
                ),
              ),
            ),
            (
              key: 'delete',
              label: t('l_delete'),
              onTap: () => close(
                () => _showDeleteConfirmation(context, database, customer),
              ),
            ),
          ]),
        ],
      );
    });
  }

  Map<String, CustomerAlerts> _getCustomerAlerts(
    List<Transaction> transactions,
  ) {
    final today = DateTime.now();
    final startOfToday = DateTime(today.year, today.month, today.day);
    final alertsByCustomer = <String, CustomerAlerts>{};

    for (final transaction in transactions) {
      if (transaction.isPaid || transaction.isExcluded) continue;

      final isInterest = transaction.isInterestEntry == true;
      final isRecurring =
          transaction.parentTransactionId != null &&
          !transaction.isRecurringParent;
      if (!isInterest && !isRecurring) continue;

      final dueDate = DateTime(
        transaction.date.year,
        transaction.date.month,
        transaction.date.day,
      );
      if (isInterest
          ? dueDate.isAfter(startOfToday)
          : !dueDate.isBefore(startOfToday)) {
        continue;
      }

      final soFar =
          alertsByCustomer[transaction.customerId] ?? const CustomerAlerts();
      final late = startOfToday.difference(dueDate).inDays > 0;
      alertsByCustomer[transaction.customerId] = CustomerAlerts(
        overdue: soFar.overdue + (late ? 1 : 0),
        dueToday: soFar.dueToday + (late ? 0 : 1),
      );
    }

    return alertsByCustomer;
  }

  void _showDeleteConfirmation(
    BuildContext context,
    AppDatabase database,
    Customer customer,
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
            'delete_customer_title',
          ),
        ),
        content: Text(
          AppTranslations.get(
            Provider.of<LanguageProvider>(
              context,
              listen: false,
            ).locale.languageCode,
            'delete_customer_msg',
          ).replaceFirst('{name}', customer.name),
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
            onPressed: () async {
              await database.deleteCustomer(customer);
              if (context.mounted) Navigator.pop(context);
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
}
