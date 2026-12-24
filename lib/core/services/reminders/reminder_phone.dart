/// Talks to the phone's notifications. Does nothing on the web.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'reminder_plan.dart';
import 'reminder_text.dart';

/// What a tap on a notification carries when it concerns several customers.
const attentionPayload = 'attention';
const customerPayload = 'customer:';

class ReminderPhone {
  static final _plugin = FlutterLocalNotificationsPlugin();

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Sets up the plugin and hands every tap to [onTap], including the one
  /// that opened the app.
  static Future<void> start(ValueChanged<String> onTap) async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
        // Permission is asked for only once there is something to remind of.
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null) onTap(payload);
      },
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    final payload = launch?.notificationResponse?.payload;
    if ((launch?.didNotificationLaunchApp ?? false) && payload != null) {
      onTap(payload);
    }
  }

  /// Asks the phone to allow notifications; false when it does not.
  static Future<bool> allow() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission() ??
          false;
    }
    return await _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.requestPermissions(alert: true, sound: true) ??
        false;
  }

  /// Puts [reminders] in place of whatever was scheduled before.
  static Future<void> schedule(List<Reminder> reminders, String lang) async {
    // Ones already showing stay where they are.
    await _plugin.cancelAllPendingNotifications();
    for (final (i, reminder) in reminders.indexed) {
      // Time may have passed while the earlier ones were being handed over.
      if (!reminder.at.isAfter(DateTime.now())) continue;
      final text = reminderText(reminder, lang);
      final customer = reminder.customerId;
      await _plugin.zonedSchedule(
        id: i + 1,
        title: text.title,
        body: text.body,
        // An instant; the local time of day is already part of it.
        scheduledDate: tz.TZDateTime.from(reminder.at.toUtc(), tz.UTC),
        payload: customer == null
            ? attentionPayload
            : '$customerPayload$customer',
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'due_dates',
            'Due date reminders',
            channelDescription: 'Interest and recurring payments falling due',
            importance: Importance.high,
            priority: Priority.high,
            styleInformation: BigTextStyleInformation(text.body),
          ),
          iOS: const DarwinNotificationDetails(),
        ),
        // Exact timing would need a further permission.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}
