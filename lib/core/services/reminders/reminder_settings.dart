import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether due date reminders are on, and at what time of day.
class ReminderSettings extends ChangeNotifier {
  static const _onKey = 'reminders_on';
  static const _timeKey = 'reminders_minutes';

  bool _on = true;
  int _minutes = 9 * 60;
  bool _loaded = false;

  ReminderSettings() {
    _load();
  }

  bool get on => _on;
  int get minutes => _minutes;

  /// False until the saved choice has been read.
  bool get loaded => _loaded;
  TimeOfDay get time => TimeOfDay(hour: _minutes ~/ 60, minute: _minutes % 60);

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    _on = prefs.getBool(_onKey) ?? true;
    _minutes = prefs.getInt(_timeKey) ?? _minutes;
    _loaded = true;
    notifyListeners();
  }

  Future<void> setOn(bool value) async {
    _on = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_onKey, value);
  }

  Future<void> setTime(TimeOfDay time) async {
    _minutes = time.hour * 60 + time.minute;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_timeKey, _minutes);
  }
}
