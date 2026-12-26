import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import '../../core/database/database.dart';
import '../../core/ui/popups.dart';
import 'package:drift/drift.dart' as drift;
import 'package:uuid/uuid.dart';

/// The sheet to add a customer, or change [customer].
Future<void> showCustomerForm(BuildContext context, {Customer? customer}) =>
    showLedgerSheet<void>(
      context,
      (_) => CustomerForm(customer: customer),
      framed: true,
    );

class CustomerForm extends StatefulWidget {
  final Customer? customer;
  const CustomerForm({super.key, this.customer});

  @override
  State<CustomerForm> createState() => _CustomerFormState();
}

class _CustomerFormState extends State<CustomerForm> {
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  bool _isLoadingContact = false;
  bool _isExcluded = false;
  bool _nameMissing = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.customer?.name);
    _phoneController = TextEditingController(
      text: widget.customer?.phoneNumber,
    );
    _isExcluded = widget.customer?.isExcluded ?? false;
  }

  bool get _canImportContacts {
    if (kIsWeb) return false; // Hide on Web to avoid unsupported browser issues
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  Future<void> _pickContact() async {
    setState(() => _isLoadingContact = true);
    try {
      if (await FlutterContacts.requestPermission()) {
        final contact = await FlutterContacts.openExternalPick();
        if (contact != null) {
          setState(() {
            _nameController.text = contact.displayName;
            if (contact.phones.isNotEmpty) {
              // Strip validation characters if needed, keeping simple for now
              _phoneController.text = contact.phones.first.number;
            }
          });
        }
      }
    } catch (e) {
      // Handle or ignore specific platform errors
      debugPrint('Error picking contact: $e');
    } finally {
      setState(() => _isLoadingContact = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.customer != null;
    final c = LedgerColors.of(context);
    String t(String key) => popText(context, key);

    return PopScaffold(
      title: t(isEditing ? 'p_edit_customer' : 'p_new_customer'),
      footer: PopButton(
        key: const ValueKey('customer-save'),
        label: t(isEditing ? 'p_save' : 'p_add_customer'),
        onTap: _submit,
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: PopField(
            key: const ValueKey('customer-name'),
            controller: _nameController,
            hint: t('p_customer_name'),
            icon: PopIcons.person,
            circle: (12, 8, 4),
            autofocus: !isEditing,
            capitalization: TextCapitalization.words,
            action: TextInputAction.next,
            onChanged: (_) => setState(() => _nameMissing = false),
            trailing: !_canImportContacts
                ? null
                : Semantics(
                    button: true,
                    label: t('p_contacts'),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _isLoadingContact ? null : _pickContact,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: _isLoadingContact
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : HomeIcon(
                                HomeIcons.addUser,
                                circle: (9, 8, 4),
                                color: c.mute,
                              ),
                      ),
                    ),
                  ),
          ),
        ),
        PopError(_nameMissing ? t('p_name_needed') : null),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: PopField(
            key: const ValueKey('customer-phone'),
            controller: _phoneController,
            hint: t('p_phone'),
            keyboard: TextInputType.phone,
          ),
        ),
        PopSwitch(
          title: t('p_exclude'),
          about: t('p_exclude_customer_about'),
          value: _isExcluded,
          onChanged: (val) => setState(() => _isExcluded = val),
        ),
      ],
    );
  }

  void _submit() async {
    if (_nameController.text.trim().isEmpty) {
      setState(() => _nameMissing = true);
      return;
    }

    final name = _nameController.text.trim();
    final phone = _phoneController.text.trim();
    final database = Provider.of<AppDatabase>(context, listen: false);

    if (widget.customer != null) {
      await database.updateCustomer(
        widget.customer!.copyWith(
          name: name,
          phoneNumber: phone,
          isExcluded: _isExcluded,
          lastUpdated: DateTime.now(),
        ),
      );
    } else {
      final uuid = const Uuid().v4();
      await database.insertCustomer(
        CustomersCompanion(
          id: drift.Value(uuid),
          name: drift.Value(name),
          phoneNumber: drift.Value(phone),
          currentBalance: const drift.Value(0.0),
          lastUpdated: drift.Value(DateTime.now()),
          isExcluded: drift.Value(_isExcluded),
        ),
      );
    }

    if (mounted) Navigator.pop(context);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }
}
