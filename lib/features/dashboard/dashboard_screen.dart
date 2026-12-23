import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/database/database.dart';
import '../../core/localization/translations.dart';
import '../../core/providers/language_provider.dart';
import '../customers/add_customer_dialog.dart';
import '../ledger/ledger_screen.dart';
import '../../core/ui/popups.dart';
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
        showLanguageSheet(context, isFirstLaunch: true);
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
            onAdd: () => showCustomerForm(context),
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
    showMenuSheet(
      context,
      title: customer.name,
      about: customer.phoneNumber.isNotEmpty
          ? customer.phoneNumber
          : t('no_phone_number'),
      choices: [
        (
          key: 'edit',
          icon: PopIcons.edit,
          circle: null,
          label: t('l_edit'),
          danger: false,
          onTap: () => showCustomerForm(context, customer: customer),
        ),
        (
          key: 'exclude',
          icon: customer.isExcluded ? PopIcons.show : PopIcons.hide,
          circle: null,
          label: t(customer.isExcluded ? 'p_include' : 'p_exclude'),
          danger: false,
          onTap: () => database.updateCustomer(
            customer.copyWith(
              isExcluded: !customer.isExcluded,
              lastUpdated: DateTime.now(),
            ),
          ),
        ),
        (
          key: 'delete',
          icon: PopIcons.trash,
          circle: null,
          label: t('l_delete'),
          danger: true,
          onTap: () => _showDeleteConfirmation(context, database, customer),
        ),
      ],
    );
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

  Future<void> _showDeleteConfirmation(
    BuildContext context,
    AppDatabase database,
    Customer customer,
  ) async {
    final delete = await askSheet<bool>(
      context,
      title: popText(context, 'p_delete_named', {'name': customer.name}),
      text: popText(context, 'p_delete_customer_text'),
      choices: [
        (
          value: true,
          label: popText(context, 'p_delete'),
          style: AskStyle.danger,
        ),
        (
          value: null,
          label: popText(context, 'p_cancel'),
          style: AskStyle.plain,
        ),
      ],
    );
    if (delete == true) await database.deleteCustomer(customer);
  }
}
