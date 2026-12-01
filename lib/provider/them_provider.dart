import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeProvider extends ChangeNotifier {
  ThemeMode _themeMode = ThemeMode.dark;
  late final Future<void> ready;
  Future<void> _save = Future<void>.value();
  bool _changed = false, _disposed = false;

  ThemeProvider() {
    ready = _loadThemeMode();
  }

  ThemeMode get themeMode => _themeMode;

  Future<void> cycleThemeMode() => updateThemeMode(switch (_themeMode) {
    ThemeMode.system => ThemeMode.dark.index,
    ThemeMode.dark => ThemeMode.light.index,
    ThemeMode.light => ThemeMode.system.index,
  });

  Future<void> _loadThemeMode() async {
    SharedPreferences prefs = await SharedPreferences.getInstance();
    if (_changed || _disposed) return;
    int themeIndex = prefs.getInt('themeMode') ?? ThemeMode.dark.index;
    _themeMode = themeIndex >= 0 && themeIndex < ThemeMode.values.length
        ? ThemeMode.values[themeIndex]
        : ThemeMode.dark;
    notifyListeners();
  }

  Future<void> updateThemeMode(int index) {
    RangeError.checkValidIndex(index, ThemeMode.values);
    _changed = true;
    _themeMode = ThemeMode.values[index];
    notifyListeners();
    // Serialize writes so rapid toggles cannot restore an older selection.
    return _save = _save.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('themeMode', index);
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
