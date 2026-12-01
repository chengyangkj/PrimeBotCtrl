import 'dart:async';
import 'package:flutter/foundation.dart';

class SurfaceVelocity {
  const SurfaceVelocity(this.forward, this.lateral, {this.estimated = false});
  final double forward, lateral;
  final bool estimated;
}

/// Real odometry wins; recent controller input provides visual-only fallback.
class SurfaceMotion extends ValueNotifier<SurfaceVelocity> {
  SurfaceMotion() : super(const SurfaceVelocity(0, 0));
  SurfaceVelocity _input = const SurfaceVelocity(0, 0);
  SurfaceVelocity? _measured;
  Timer? _measurementExpiry, _inputExpiry;
  bool _disposed = false;

  void receiveVelocity(double forward, double lateral) {
    if (_disposed || !forward.isFinite || !lateral.isFinite) return;
    _measured = SurfaceVelocity(forward, lateral);
    _measurementExpiry?.cancel();
    _measurementExpiry = Timer(const Duration(seconds: 2), () {
      _measured = null;
      _sync();
    });
    _sync();
  }

  void receiveInput(double forward, double lateral) {
    if (_disposed) return;
    _input = SurfaceVelocity(forward * 0.7, lateral * 0.7, estimated: true);
    _inputExpiry?.cancel();
    _inputExpiry = Timer(const Duration(milliseconds: 300), () {
      _input = const SurfaceVelocity(0, 0);
      _sync();
    });
    _sync();
  }

  void _sync() {
    if (!_disposed) value = _measured ?? _input;
  }

  void clear() {
    if (_disposed) return;
    _measurementExpiry?.cancel();
    _inputExpiry?.cancel();
    _measured = null;
    _input = const SurfaceVelocity(0, 0);
    _sync();
  }

  @override
  void dispose() {
    clear();
    _disposed = true;
    super.dispose();
  }
}
