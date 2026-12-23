import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import '../../../core/services/backup_service.dart';
import '../../../core/services/google_drive_storage_service.dart';
import '../../../core/ui/popups.dart';

Future<void> showRestoreSheet(BuildContext context) => showLedgerSheet<void>(
  context,
  (_) => const RestoreBackupDialog(),
  framed: true,
);

class RestoreBackupDialog extends StatefulWidget {
  const RestoreBackupDialog({super.key});

  @override
  State<RestoreBackupDialog> createState() => _RestoreBackupDialogState();
}

class _RestoreBackupDialogState extends State<RestoreBackupDialog> {
  bool _isLoading = true;
  List<drive.File> _backups = [];
  String? _error;
  bool _isRestoring = false;
  DateTime? _lastFetch;

  @override
  void initState() {
    super.initState();
    _fetchBackups();
  }

  Future<void> _fetchBackups() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final storageService = context.read<GoogleDriveStorageService>();
      final backups = await storageService.listBackups();
      if (mounted) {
        setState(() {
          _backups = backups;
          _isLoading = false;
          _lastFetch = DateTime.now();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _restoreBackup(drive.File backup) async {
    if (backup.id == null) return;
    final storageService = context.read<GoogleDriveStorageService>();
    final backupService = context.read<BackupService>();
    setState(() {
      _isRestoring = true;
    });

    try {
      final bytes = await storageService.downloadBackup(backup.id!);

      final jsonString = utf8.decode(bytes);

      await backupService.restoreFromJsonString(jsonString);

      if (mounted) {
        showToast(context, 'Restore successful.');
        Navigator.pop(context); // Close the sheet
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isRestoring = false;
        });
        showToast(context, 'Error: $e', ToastKind.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LedgerColors.of(context);
    if (_isRestoring) {
      return const PopScope(
        canPop: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: 36),
          child: PopBusy(
            title: 'Restoring backup',
            text: 'Please do not close the app.',
          ),
        ),
      );
    }

    Widget note(String title, String text) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 8),
      child: Column(
        children: [
          Text(title, style: c.style(15, weight: FontWeight.w700)),
          Text(
            text,
            textAlign: TextAlign.center,
            style: c.style(13, color: c.mute),
          ),
        ],
      ),
    );

    final count = _backups.length;
    return PopScaffold(
      title: 'Restore from Drive',
      about: _isLoading || _error != null || count == 0
          ? null
          : '$count ${count == 1 ? 'backup' : 'backups'} found · checked '
                '${DateFormat.jm().format(_lastFetch!)}',
      footer: PopButton(
        label: 'Refresh',
        onTap: _isLoading ? null : _fetchBackups,
      ),
      children: [
        if (_isLoading)
          const Padding(
            padding: EdgeInsets.only(top: 20),
            child: PopBusy(title: 'Looking for backups', text: ''),
          )
        else if (_error != null)
          note('Could not load backups', _error!)
        else if (count == 0)
          note(
            'No backups found',
            'We checked your hidden app data folder on Google Drive.',
          )
        else ...[
          const SizedBox(height: 8),
          for (final (i, backup) in _backups.indexed) _row(c, backup, i > 0),
        ],
      ],
    );
  }

  String _when(drive.File backup) => DateFormat.yMMMd().add_jm().format(
    (backup.modifiedTime ?? backup.createdTime ?? DateTime.now()).toLocal(),
  );

  Widget _row(LedgerColors c, drive.File backup, bool divider) {
    final sizeMb = ((int.tryParse(backup.size ?? '') ?? 0) / 1024 / 1024)
        .toStringAsFixed(2);
    return LedgerLine(
      divider: divider,
      onTap: () => _confirmRestore(backup),
      leading: HomeIcon(PopIcons.file, color: c.mute),
      middle: Text(
        '${_when(backup)} · $sizeMb MB',
        style: c.style(15, weight: FontWeight.w500),
      ),
    );
  }

  Future<void> _confirmRestore(drive.File backup) async {
    final restore = await askSheet<bool>(
      context,
      title: 'Restore this backup?',
      text:
          'This replaces all current data with the backup. This cannot be '
          'undone.',
      value: ('Backup', _when(backup)),
      choices: const [
        (value: true, label: 'Restore', style: AskStyle.danger),
        (value: null, label: 'Cancel', style: AskStyle.plain),
      ],
    );
    if (restore == true && mounted) await _restoreBackup(backup);
  }
}
