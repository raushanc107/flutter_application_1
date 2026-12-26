import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/database/database.dart';
import '../../core/providers/language_provider.dart';
import '../../core/providers/theme_provider.dart';
import '../../core/services/backup_manager.dart';
import '../../core/services/backup_service.dart';
import '../../core/services/widgets/widget_phone.dart';
import '../../core/services/reminders/reminder_phone.dart';
import '../../core/services/reminders/reminder_settings.dart';
import '../../core/ui/page.dart';
import '../../core/ui/popups.dart';
import '../cards/card_management_screen.dart';
import '../reports/reports_screen.dart';
import 'backup_settings_screen.dart';
import 'components/factory_reset_dialog.dart';
import 'components/language_selection_dialog.dart';
import 'components/reminder_template_dialog.dart';
import 'components/theme_selection_dialog.dart';
import 'notification_settings_screen.dart';
import 'widget_settings_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  void _open(BuildContext context, Widget screen) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

  Future<void> _export(BuildContext context) async {
    final database = Provider.of<AppDatabase>(context, listen: false);
    try {
      await BackupService(database).exportData();
    } catch (e) {
      if (context.mounted) {
        showToast(context, 'Export failed: $e', ToastKind.error);
      }
    }
  }

  Future<void> _import(BuildContext context) async {
    final database = Provider.of<AppDatabase>(context, listen: false);
    try {
      final result = await BackupService(database).importData();
      if (!context.mounted) return;
      await askSheet<bool>(
        context,
        title: 'Import successful',
        text:
            'Added ${result['customers']} customers and ${result['transactions']} transactions'
            '${(result['savedCards'] ?? 0) > 0 ? ' and ${result['savedCards']} cards' : ''}.',
        choices: const [(value: true, label: 'Done', style: AskStyle.main)],
      );
    } catch (e) {
      if (context.mounted) {
        showToast(context, 'Import failed: $e', ToastKind.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final language = Provider.of<LanguageProvider>(context);
    final backup = Provider.of<BackupManager>(context);
    final c = LedgerColors.of(context);
    final reminders = Provider.of<ReminderSettings>(context);
    String t(String key) => popText(context, key);

    return PageScaffold(
      title: t('settings_title'),
      children: [
        PageGroup(t('s_general'), [
          PageRow(
            key: const ValueKey('settings-language'),
            icon: PageIcons.language,
            title: t('language_label'),
            value: language.languageNativeName,
            onTap: () => showLanguageSheet(context),
          ),
          PageRow(
            key: const ValueKey('settings-theme'),
            icon: PageIcons.theme,
            title: t('s_theme'),
            value: t(switch (theme.themeMode) {
              ThemeMode.light => 'theme_light',
              ThemeMode.dark => 'theme_dark',
              ThemeMode.system => 's_system',
            }),
            onTap: () => showThemeSheet(context),
          ),
          PageRow(
            icon: PageIcons.message,
            title: t('s_reminder'),
            about: t('s_reminder_about'),
            onTap: () => showReminderTemplates(context),
          ),
          // There are no scheduled notifications on the web.
          if (ReminderPhone.supported)
            PageRow(
              key: const ValueKey('settings-notifications'),
              icon: PageIcons.bell,
              title: t('n_title'),
              value: t(reminders.on ? 'n_on' : 'n_off'),
              onTap: () => _open(context, const NotificationSettingsScreen()),
            ),
          if (WidgetPhone.supported)
            PageRow(
              key: const ValueKey('settings-widgets'),
              icon: PageIcons.widgets,
              title: t('w_title'),
              onTap: () => _open(context, const WidgetSettingsScreen()),
            ),
        ]),
        PageGroup(t('s_money'), [
          PageRow(
            icon: PageIcons.reports,
            title: t('reports_label'),
            about: t('reports_desc'),
            onTap: () => _open(context, const ReportsScreen()),
          ),
          PageRow(
            icon: PageIcons.card,
            title: t('s_cards'),
            about: t('s_cards_about'),
            onTap: () => _open(context, const CardManagementScreen()),
          ),
        ]),
        PageGroup(t('s_data'), [
          PageRow(
            key: const ValueKey('settings-drive'),
            icon: PageIcons.cloud,
            title: t('s_drive'),
            // There is no automatic backup on the web to report.
            value: kIsWeb
                ? null
                : backup.autoBackupEnabled
                ? t('s_${backup.frequency}')
                : t('s_off'),
            onTap: () => _open(context, const BackupSettingsScreen()),
          ),
          PageRow(
            icon: PageIcons.down,
            title: t('s_export'),
            about: t('export_desc'),
            mark: null,
            onTap: () => _export(context),
          ),
          PageRow(
            icon: PageIcons.up,
            title: t('s_import'),
            about: t('import_desc'),
            mark: null,
            onTap: () => _import(context),
          ),
        ]),
        PageGroup(t('s_about'), [
          PageRow(
            icon: PageIcons.shield,
            title: t('s_privacy'),
            mark: PageIcons.out,
            onTap: () => launchUrl(
              Uri.parse(
                'https://raushanc107.github.io/khatabook/privacy-policy.html',
              ),
              mode: LaunchMode.inAppBrowserView,
            ),
          ),
          PageRow(
            icon: PageIcons.help,
            title: t('s_help'),
            mark: PageIcons.out,
            onTap: () async {
              final url = Uri.parse('https://raushanc107.github.io/Portfolio/');
              if (await canLaunchUrl(url)) {
                await launchUrl(url, mode: LaunchMode.inAppWebView);
              }
            },
          ),
          PageRow(
            icon: PageIcons.info,
            title: t('version_label'),
            value: '1.2.0',
            mark: null,
          ),
        ]),
        PageGroup(t('s_danger'), [
          PageRow(
            icon: PageIcons.trash,
            title: t('s_reset'),
            about: t('s_reset_about'),
            mark: null,
            danger: true,
            onTap: () => showFactoryReset(context),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
          child: Text(
            t('made_with_love'),
            textAlign: TextAlign.center,
            style: c.style(12, color: c.mute),
          ),
        ),
      ],
    );
  }
}
