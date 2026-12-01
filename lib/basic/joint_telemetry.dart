import 'dart:async';
import 'package:flutter/foundation.dart';
import 'urdf_model.dart';

class JointReading {
  const JointReading(this.position, this.received, this.priority);
  final double position;
  final DateTime received;
  final int priority;
}

class JointTelemetry extends ChangeNotifier {
  JointTelemetry({DateTime Function()? now}) : _now = now ?? DateTime.now;
  final DateTime Function() _now;
  final _readings = <String, JointReading>{};
  static const expiry = Duration(seconds: 2);
  Timer? _notification, _expiry;
  bool _disposed = false;
  Map<String, double> get positions => {
    for (final e in _readings.entries) e.key: e.value.position,
  };
  Set<String> get liveNames =>
      _readings.entries
          .where((e) => _now().difference(e.value.received) < expiry)
          .map((e) => e.key)
          .toSet();
  void receive(Map<String, dynamic> message, {int priority = 2}) {
    final now = _now();
    final values = <String, double>{};
    final joints = message['joints'];
    if (joints is List) {
      for (final joint in joints) {
        if (joint is Map &&
            joint['name'] is String &&
            joint['position'] is num &&
            (joint['position'] as num).isFinite) {
          values[joint['name'] as String] =
              (joint['position'] as num).toDouble();
        }
      }
    } else {
      final names = message['name'], positions = message['position'];
      if (names is List &&
          positions is List &&
          names.length == positions.length) {
        for (var i = 0; i < names.length; i++) {
          if (names[i] is String &&
              positions[i] is num &&
              (positions[i] as num).isFinite) {
            values[names[i] as String] = (positions[i] as num).toDouble();
          }
        }
      }
    }
    var changed = false;
    for (final e in values.entries) {
      final name = canonicalJointName(e.key);
      if (name.isEmpty) continue;
      final old = _readings[name];
      if (old != null &&
          old.priority > priority &&
          now.difference(old.received) < expiry)
        continue;
      _readings[name] = JointReading(e.value, now, priority);
      changed = true;
    }
    if (!changed || _disposed) return;
    _notification ??= Timer(const Duration(milliseconds: 33), () {
      _notification = null;
      if (!_disposed) notifyListeners();
    });
    _expiry?.cancel();
    _expiry = Timer(expiry, () {
      if (!_disposed) notifyListeners();
    });
  }

  void clear() {
    _notification?.cancel();
    _notification = null;
    _expiry?.cancel();
    _expiry = null;
    _readings.clear();
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _notification?.cancel();
    _expiry?.cancel();
    super.dispose();
  }
}
