import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/database/database.dart';
import '../../../core/services/backup_service.dart';
import '../../../core/ui/popups.dart';

/// Offers a backup, then deletes everything.
Future<void> showFactoryReset(BuildContext context) async {
  final database = Provider.of<AppDatabase>(context, listen: false);
  while (context.mounted) {
    final answer = await askSheet<String>(
      context,
      title: popText(context, 'reset_confirm_title'),
      text: popText(context, 'reset_confirm_msg'),
      choices: [
        (
          value: 'export',
          label: popText(context, 'export_label'),
          style: AskStyle.main,
        ),
        (
          value: 'reset',
          label: popText(context, 'reset_btn'),
          style: AskStyle.danger,
        ),
        (
          value: null,
          label: popText(context, 'p_cancel'),
          style: AskStyle.plain,
        ),
      ],
    );
    if (answer == 'export') {
      try {
        await BackupService(database).exportData();
      } catch (e) {
        if (context.mounted) {
          showToast(context, 'Export failed: $e', ToastKind.error);
        }
      }
      continue;
    }
    if (answer == 'reset') {
      await database.deleteAllData();
      if (context.mounted) {
        showToast(context, 'Data cleared successfully');
        Navigator.pop(context); // Go back from settings
      }
    }
    return;
  }
}
