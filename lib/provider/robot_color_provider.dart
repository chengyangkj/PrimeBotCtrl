import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../basic/robot_colors.dart';

class RobotColorProvider extends ChangeNotifier {
  RobotColorProvider() {
    ready = _load();
  }

  static const preferenceKey = 'robotColors.v1';
  late final Future<void> ready;
  RobotColors _saved = RobotColors();
  RobotColors? _preview;
  bool _disposed = false;
  double _editorWidth = 0;
  double get editorWidth => _editorWidth;
  RobotColors get colors => _preview ?? _saved;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final source = prefs.getString(preferenceKey);
    if (_disposed || source == null) return;
    try {
      final decoded = jsonDecode(source);
      if (decoded is Map<String, dynamic>) {
        _saved = RobotColors.fromJson(decoded);
        notifyListeners();
      }
    } on FormatException {
      // A damaged preference falls back to original model colors.
    }
  }

  void beginEditing(double width) {
    if (_disposed) return;
    _editorWidth = width;
    notifyListeners();
  }

  void endEditing() {
    if (_disposed || (_editorWidth == 0 && _preview == null)) return;
    _editorWidth = 0;
    _preview = null;
    notifyListeners();
  }

  void preview(RobotColors colors) {
    if (_disposed) return;
    _preview = colors;
    notifyListeners();
  }

  void cancelPreview() {
    if (_disposed || _preview == null) return;
    _preview = null;
    notifyListeners();
  }

  Future<void> save(RobotColors colors) async {
    await ready;
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(preferenceKey, jsonEncode(colors.toJson()))) {
      throw StateError('Could not save robot colors');
    }
    if (_disposed) return;
    _saved = colors;
    _preview = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
