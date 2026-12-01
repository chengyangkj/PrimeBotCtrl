import 'dart:async';
import 'package:flutter/foundation.dart';

class RemoteInput {
  const RemoteInput({this.forward = 0, this.lateral = 0, this.angular = 0});
  final double forward, lateral, angular;
  bool get isZero => forward == 0 && lateral == 0 && angular == 0;
  static double axis(double value) =>
      !value.isFinite || value.abs() <= 0.08
          ? 0
          : value.clamp(-1.0, 1.0).toDouble();
  factory RemoteInput.normalized(
    double forward,
    double lateral,
    double angular,
  ) => RemoteInput(
    forward: axis(forward),
    lateral: axis(lateral),
    angular: axis(angular),
  );
}

enum RemotePhase { idle, driving, error }

/// Sends normalized app_proxy input directly. Mode selection belongs exclusively
/// to explicit action buttons; no service or MC-state gate is used by the sticks.
class AppRemoteController extends ChangeNotifier {
  AppRemoteController({required this.isConnected, required this.publish});
  final bool Function() isConnected;
  final void Function(RemoteInput) publish;
  static const period = Duration(milliseconds: 50);
  RemotePhase phase = RemotePhase.idle;
  String message = '';
  RemoteInput _input = const RemoteInput();
  Timer? _timer;
  bool _disposed = false, _blocked = false;

  void _status(RemotePhase value, [String text = '']) {
    if (_disposed || (phase == value && message == text)) return;
    phase = value;
    message = text;
    notifyListeners();
  }

  void setInput(RemoteInput input) {
    if (_disposed) return;
    _input = RemoteInput.normalized(
      input.forward,
      input.lateral,
      input.angular,
    );
    if (_input.isZero) {
      if (phase != RemotePhase.idle) stop(requireRelease: false);
      _blocked = false;
      return;
    }
    if (_blocked) return;
    if (!isConnected()) {
      _blocked = true;
      _status(RemotePhase.error, '请先连接机器人');
      return;
    }
    if (phase != RemotePhase.driving) {
      _timer?.cancel();
      _status(RemotePhase.driving);
      _tick();
      if (phase == RemotePhase.driving) {
        _timer = Timer.periodic(period, (_) => _tick());
      }
    }
  }

  bool _send(RemoteInput input) {
    if (!isConnected() || _disposed) return false;
    try {
      publish(input);
      return true;
    } catch (_) {
      disconnect();
      _status(RemotePhase.error, '遥控连接中断');
      return false;
    }
  }

  void _tick() {
    if (!isConnected()) {
      disconnect();
      return;
    }
    _send(_input);
  }

  void stop({bool requireRelease = true}) {
    if (_disposed) return;
    _timer?.cancel();
    _timer = null;
    _blocked = requireRelease ? (_blocked || !_input.isZero) : false;
    _input = const RemoteInput();
    _status(RemotePhase.idle);
    if (!isConnected()) return;
    if (!_send(const RemoteInput())) return;
    var remaining = 5;
    _timer = Timer.periodic(period, (timer) {
      if (_disposed || !isConnected() || --remaining < 0) {
        timer.cancel();
        _timer = null;
        return;
      }
      _send(const RemoteInput());
    });
  }

  void disconnect() {
    final wasDriving = phase == RemotePhase.driving;
    _timer?.cancel();
    _timer = null;
    _input = const RemoteInput();
    _blocked = true;
    _status(
      wasDriving ? RemotePhase.error : RemotePhase.idle,
      wasDriving ? '遥控连接中断' : '',
    );
  }

  @override
  void dispose() {
    if (_disposed) return;
    if (isConnected()) _send(const RemoteInput());
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
