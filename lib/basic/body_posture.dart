import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';

class BodyPosture {
  const BodyPosture({
    required this.roll,
    required this.pitch,
    required this.lying,
    this.yaw,
    this.yawOrigin,
  });
  final double roll, pitch;
  final double? yaw;
  final double? yawOrigin;
  final bool lying;

  @override
  bool operator ==(Object other) =>
      other is BodyPosture &&
      roll == other.roll &&
      pitch == other.pitch &&
      yaw == other.yaw &&
      yawOrigin == other.yawOrigin &&
      lying == other.lying;
  @override
  int get hashCode => Object.hash(roll, pitch, yaw, yawOrigin, lying);
}

/// Confirms a sustained pitch from consecutive measured feedback samples.
class BodyPostureTelemetry extends ValueNotifier<BodyPosture?> {
  BodyPostureTelemetry({
    this.enterPitch = math.pi / 3,
    this.exitPitch = math.pi / 4,
    this.hold = const Duration(milliseconds: 500),
    this.maxGap = const Duration(milliseconds: 250),
    this.timeout = const Duration(seconds: 2),
  }) : assert(enterPitch > exitPitch && exitPitch >= 0),
       super(null);

  final double enterPitch, exitPitch;
  final Duration hold, maxGap, timeout;
  final _clock = Stopwatch()..start();
  Duration? _lastSample, _candidateSince;
  Timer? _expiry;
  bool _lying = false, _disposed = false;
  double? _yawOrigin;

  void receive(Map<String, dynamic> message, {Duration? at}) {
    if (_disposed) return;
    final posture = message['posture'];
    if (posture is! Map) return;
    final roll = posture['roll'],
        pitch = posture['pitch'],
        yaw = posture['yaw'];
    if (roll is! num ||
        pitch is! num ||
        !roll.isFinite ||
        !pitch.isFinite ||
        roll.abs() > math.pi ||
        pitch.abs() > math.pi)
      return;
    final now = at ?? _clock.elapsed;
    if (_lastSample == null ||
        now < _lastSample! ||
        now - _lastSample! > maxGap) {
      _candidateSince = null;
    }
    _lastSample = now;
    final shouldChange = _lying
        ? pitch.abs() < exitPitch
        : pitch.abs() > enterPitch;
    if (shouldChange) {
      _candidateSince ??= now;
      if (now - _candidateSince! >= hold) {
        _lying = !_lying;
        _candidateSince = null;
      }
    } else {
      _candidateSince = null;
    }
    final validYaw = yaw is num && yaw.isFinite ? yaw.toDouble() : null;
    _yawOrigin ??= validYaw;
    value = BodyPosture(
      roll: roll.toDouble(),
      pitch: pitch.toDouble(),
      yaw: validYaw,
      yawOrigin: _yawOrigin,
      lying: _lying,
    );
    _expiry?.cancel();
    _expiry = Timer(timeout, clear);
  }

  void clear() {
    if (_disposed) return;
    _expiry?.cancel();
    _expiry = null;
    _lastSample = _candidateSince = null;
    _lying = false;
    value = null;
  }

  @override
  void dispose() {
    _expiry?.cancel();
    _clock.stop();
    _disposed = true;
    super.dispose();
  }
}
