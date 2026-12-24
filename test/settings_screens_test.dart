import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatabook/core/providers/language_provider.dart';
import 'package:khatabook/core/providers/theme_provider.dart';
import 'package:khatabook/core/services/backup_manager.dart';
import 'package:khatabook/core/services/reminders/reminder_settings.dart';
import 'package:khatabook/core/services/widgets/widget_settings.dart';
import 'package:khatabook/features/settings/backup_view.dart';
import 'package:khatabook/features/settings/settings_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeBackup extends ChangeNotifier implements BackupManager {
  @override
  bool get autoBackupEnabled => true;
  @override
  String get frequency => 'weekly';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> show(WidgetTester tester, Widget screen) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(390, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => LanguageProvider()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => ReminderSettings()),
        ChangeNotifierProvider(create: (_) => WidgetSettings()),
        ChangeNotifierProvider<BackupManager>(create: (_) => FakeBackup()),
      ],
      child: MaterialApp(home: screen),
    ),
  );
  await tester.pump();
}

BackupView backup({
  bool busy = false,
  bool failed = false,
  bool auto = true,
  bool schedules = true,
  DateTime? last,
  ValueChanged<String>? onFrequency,
}) => BackupView(
  name: 'Test Person',
  email: 'test@example.com',
  schedules: schedules,
  auto: auto,
  frequency: 'daily',
  wifiOnly: true,
  busy: busy,
  failed: failed,
  lastBackup: last,
  onBackUp: () {},
  onAuto: (_) {},
  onFrequency: onFrequency ?? (_) {},
  onWifiOnly: (_) {},
  onRestore: () {},
  onDisconnect: () {},
);

void main() {
  testWidgets('settings lists every option with what it is set to', (
    tester,
  ) async {
    await show(tester, const SettingsScreen());
    for (final text in ['English', 'System default', 'Weekly']) {
      expect(find.text(text), findsOneWidget);
    }
    await tester.scrollUntilVisible(find.text('Made with ❤️ in India'), 200);
    expect(find.text('Factory reset'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the backup screen shows how the backup stands', (tester) async {
    await show(tester, backup());
    expect(find.text('Not backed up yet'), findsOneWidget);
    expect(find.text('Back up now'), findsOneWidget);
    expect(find.text('T'), findsOneWidget);

    await show(tester, backup(failed: true));
    expect(find.text('Last backup failed'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);

    await show(tester, backup(last: DateTime.now()));
    expect(find.text('Backed up just now'), findsOneWidget);

    await show(tester, backup(busy: true));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Backing up…'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('frequency is picked in place and hides with auto off', (
    tester,
  ) async {
    String? chosen;
    await show(tester, backup(onFrequency: (v) => chosen = v));
    await tester.tap(find.text('Monthly'));
    expect(chosen, 'monthly');

    await show(tester, backup(auto: false));
    expect(find.text('Monthly'), findsNothing);
    expect(find.text('Wi-Fi only'), findsNothing);

    await show(tester, backup(schedules: false));
    expect(find.text('Auto backup'), findsNothing);
  });
}
