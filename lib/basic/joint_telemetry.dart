import 'dart:async';
import 'package:flutter/foundation.dart';
import 'urdf_model.dart';

class JointTelemetry extends ChangeNotifier {
  JointTelemetry({DateTime Function()? now}) : _now = now ?? DateTime.now;
  final DateTime Function() _now;
  ({Map<String, double> positions, DateTime received})? _hal, _upperBody;
  static const expiry = Duration(seconds: 2);
  Timer? _notification, _expiry;
  bool _disposed = false;

  bool _isLive(DateTime received) => _now().difference(received) < expiry;

  ({Map<String, double> positions, DateTime received})? get _active {
    final hal = _hal;
    final upper = _upperBody;
    if (hal == null) return upper;
    if (upper == null || _isLive(hal.received)) return hal;
    // When both inputs stop, keep the last pose that could have been shown.
    return upper.received.isAfter(hal.received) ? upper : hal;
  }

  Map<String, double> get positions => _active?.positions ?? const {};

  bool get hasLiveHal => _hal != null && _isLive(_hal!.received);

  Set<String> get liveNames {
    final active = _active;
    if (active == null || !_isLive(active.received)) return {};
    return active.positions.keys.toSet();
  }

  void receive(Map<String, dynamic> message, {bool fromHal = false}) {
    if (_disposed) return;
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
    final positions = {
      for (final e in values.entries)
        if (canonicalJointName(e.key) case final name when name.isNotEmpty)
          name: e.value,
    };
    if (positions.isEmpty) return;
    final reading = (
      positions: Map<String, double>.unmodifiable(positions),
      received: _now(),
    );
    if (fromHal) {
      _hal = reading;
    } else {
      _upperBody = reading;
      final hal = _hal;
      if (hal != null && _isLive(hal.received)) return;
    }
    _notification ??= Timer(const Duration(milliseconds: 33), () {
      _notification = null;
      if (!_disposed) notifyListeners();
    });
    _scheduleExpiry();
  }

  void _scheduleExpiry() {
    _expiry?.cancel();
    final active = _active;
    if (active == null) return;
    final remaining = expiry - _now().difference(active.received);
    if (remaining <= Duration.zero) return;
    _expiry = Timer(remaining, () {
      if (_disposed) return;
      _scheduleExpiry();
      notifyListeners();
    });
  }

  void clear() {
    _notification?.cancel();
    _notification = null;
    _expiry?.cancel();
    _expiry = null;
    _hal = null;
    _upperBody = null;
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
