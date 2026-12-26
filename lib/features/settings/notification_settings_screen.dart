import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/services/reminders/reminder_phone.dart';
import '../../core/services/reminders/reminder_settings.dart';
import '../../core/ui/page.dart';
import '../../core/ui/popups.dart';

class NotificationSettingsScreen extends StatelessWidget {
  const NotificationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final reminders = Provider.of<ReminderSettings>(context);
    String t(String key) => popText(context, key);

    return PageScaffold(
      title: t('n_title'),
      children: [
        PageGroup(t('n_group'), [
          PopSwitch(
            key: const ValueKey('settings-due'),
            title: t('n_setting'),
            about: t('n_setting_about'),
            value: reminders.on,
            onChanged: (on) async {
              await reminders.setOn(on);
              if (on && !await ReminderPhone.allow() && context.mounted) {
                showToast(context, t('n_blocked'), ToastKind.info);
              }
            },
          ),
          if (reminders.on)
            PageRow(
              key: const ValueKey('settings-due-time'),
              icon: PopIcons.time,
              circle: PopIcons.timeFace,
              title: t('n_time'),
              value: reminders.time.format(context),
              onTap: () async {
                final time = await pickTime(context, initial: reminders.time);
                if (time != null) await reminders.setTime(time);
              },
            ),
        ]),
      ],
    );
  }
}
