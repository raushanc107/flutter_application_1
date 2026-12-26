import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/backup_manager.dart';
import '../../core/services/google_drive_auth_service.dart';
import '../../core/ui/popups.dart';
import 'backup_view.dart';
import 'components/restore_backup_dialog.dart';

class BackupSettingsScreen extends StatelessWidget {
  const BackupSettingsScreen({super.key});

  Future<void> _connect(
    BuildContext context,
    GoogleDriveAuthService auth,
  ) async {
    try {
      await auth.signIn();
    } on DriveAccessDenied catch (e) {
      if (context.mounted) showToast(context, '$e', ToastKind.error);
    } catch (e) {
      if (context.mounted) {
        showToast(context, 'Connection failed: $e', ToastKind.error);
      }
    }
  }

  Future<void> _backUp(BuildContext context, BackupManager manager) async {
    final error = await manager.performBackup();
    if (!context.mounted) return;
    if (error == null) {
      showToast(context, 'Backup successful!');
    } else {
      showToast(context, 'Backup failed: $error', ToastKind.error);
    }
  }

  Future<void> _disconnect(
    BuildContext context,
    GoogleDriveAuthService auth,
  ) async {
    final confirm = await askSheet<bool>(
      context,
      title: 'Disconnect account?',
      text:
          'Auto backup will be turned off. Your backups on Drive '
          'remain.',
      choices: const [
        (value: true, label: 'Disconnect', style: AskStyle.danger),
        (value: null, label: 'Cancel', style: AskStyle.plain),
      ],
    );
    if (confirm == true) await auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final manager = Provider.of<BackupManager>(context);
    final auth = Provider.of<GoogleDriveAuthService>(context);
    final user = auth.currentUser;

    if (user == null) {
      return BackupConnectView(onConnect: () => _connect(context, auth));
    }
    final status = manager.lastBackupStatus;
    return BackupView(
      name: user.displayName ?? 'Google User',
      email: user.email,
      photoUrl: user.photoUrl,
      // Automatic backup only runs in the mobile app.
      schedules: !kIsWeb,
      auto: manager.autoBackupEnabled,
      frequency: manager.frequency,
      wifiOnly: manager.wifiOnly,
      busy: manager.isBackingUp,
      failed: status != null && status != 'success',
      lastBackup: manager.lastBackupTime,
      onBackUp: () => _backUp(context, manager),
      onAuto: (on) => manager.updateSettings(enabled: on),
      onFrequency: (value) => manager.updateSettings(frequency: value),
      onWifiOnly: (on) => manager.updateSettings(wifiOnly: on),
      onRestore: () => showRestoreSheet(context),
      onDisconnect: () => _disconnect(context, auth),
    );
  }
}
