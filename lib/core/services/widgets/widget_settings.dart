import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether the home screen widgets leave out the amounts.
class WidgetSettings extends ChangeNotifier {
  static const _hideKey = 'widgets_hide_amounts';

  bool _hidden = false;
  bool _loaded = false;

  WidgetSettings() {
    _load();
  }

  bool get hidden => _hidden;

  /// False until the saved choice has been read.
  bool get loaded => _loaded;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    _hidden = prefs.getBool(_hideKey) ?? false;
    _loaded = true;
    notifyListeners();
  }

  Future<void> setHidden(bool value) async {
    _hidden = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_hideKey, value);
  }
}
