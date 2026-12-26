/// Talks to the home screen widgets. Android and iPhone only.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class WidgetPhone {
  static const _channel = MethodChannel('hisabdiary/widgets');

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Hands every tap on a widget to [onTap], including the one that opened
  /// the app.
  static Future<void> start(ValueChanged<String> onTap) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'open') onTap(call.arguments as String);
    });
    final link = await _channel.invokeMethod<String>('takeLink');
    if (link != null) onTap(link);
  }

  static Future<void> update(Map<String, Object> data) =>
      _channel.invokeMethod('update', jsonEncode(data));
}
