import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/ui/popups.dart';

Future<void> showReminderTemplates(BuildContext context) =>
    showLedgerSheet<void>(
      context,
      (_) => const ReminderTemplateDialog(),
      framed: true,
    );

class ReminderTemplateDialog extends StatefulWidget {
  const ReminderTemplateDialog({super.key});

  @override
  State<ReminderTemplateDialog> createState() => _ReminderTemplateDialogState();
}

class _ReminderTemplateDialogState extends State<ReminderTemplateDialog> {
  final TextEditingController _creditController = TextEditingController();
  bool _isLoading = true;

  static const String keyCredit = 'template_credit'; // You will get

  // Default templates
  static const String defaultCredit =
      "Hello {name}, your pending balance is {amount}. Please pay at your earliest convenience.";

  @override
  void initState() {
    super.initState();
    _loadTemplates();
  }

  Future<void> _loadTemplates() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _creditController.text = prefs.getString(keyCredit) ?? defaultCredit;
      _isLoading = false;
    });
  }

  Future<void> _saveTemplates() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(keyCredit, _creditController.text);
    if (mounted) {
      showToast(context, 'Templates saved successfully');
      Navigator.pop(context);
    }
  }

  Future<void> _resetDefaults() async {
    setState(() {
      _creditController.text = defaultCredit;
    });
  }

  @override
  void dispose() {
    _creditController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    return PopScaffold(
      title: 'Reminder message',
      about: 'Sent on WhatsApp and SMS',
      footer: PopButton(
        key: const ValueKey('template-save'),
        label: 'Save',
        onTap: _isLoading ? null : _saveTemplates,
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: PopField(
            controller: _creditController,
            hint: 'Message',
            lines: 4,
            keyboard: TextInputType.multiline,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
          child: Text(
            "{name} is the customer's name, {amount} is the balance.",
            style: c.style(12, color: c.mute),
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _resetDefaults,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
              child: Text(
                'Reset to default',
                style: c.style(15, weight: FontWeight.w600, color: c.accent),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
