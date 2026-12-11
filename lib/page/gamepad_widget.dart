import 'dart:async';
import 'control_toast.dart';
import 'control_style.dart';
import 'package:ros_flutter_gui_app/service/action_tap_gate.dart';
import 'package:flutter/material.dart';
import 'package:gamepads/gamepads.dart';
import 'package:provider/provider.dart';
import 'package:ros_flutter_gui_app/global/setting.dart';
import 'package:ros_flutter_gui_app/provider/ros_channel.dart';
import 'package:ros_flutter_gui_app/service/app_remote_controller.dart';

class GamepadWidget extends StatefulWidget {
  const GamepadWidget({super.key});
  @override
  State<GamepadWidget> createState() => _GamepadWidgetState();
}

class _GamepadWidgetState extends State<GamepadWidget>
    with WidgetsBindingObserver {
  StreamSubscription<GamepadEvent>? _events;
  Timer? _deviceTimer;
  String? _device;
  final _pressed = <String>{};
  double _forward = 0, _lateral = 0, _angular = 0;
  int _reset = 0;
  bool _buttonPending = false, _foreground = true;
  final _tapGate = ActionTapGate();
  bool _pollPending = false, _physicalBlocked = true;
  int _inputGeneration = 0;
  final _physicalAxes = <KeyName, double>{};
  RosChannel? _channel;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _events = Gamepads.events.listen(_event, onError: (_) => _stop());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final channel = context.read<RosChannel>();
    if (_channel != channel) {
      _channel?.remote.removeListener(_remoteFeedback);
      _channel = channel;
      channel.remote.addListener(_remoteFeedback);
    }
    if (ModalRoute.of(context)?.isCurrent == false) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _stop();
      });
    }
  }

  void _remoteFeedback() {
    if (mounted && _foreground && _channel?.remote.phase == RemotePhase.error) {
      showControlToast(context, _channel!.remote.message);
    }
  }

  void _send() => _channel?.remote.setInput(
    RemoteInput.normalized(_forward, _lateral, _angular),
  );
  void _stop() {
    _inputGeneration++;
    _tapGate.clear();
    _physicalBlocked = true;
    _channel?.remote.stop();
    _forward = _lateral = _angular = 0;
    _channel?.remote.setInput(const RemoteInput());
    if (mounted) setState(() => _reset++);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) _stop();
  }

  void _event(GamepadEvent event) {
    if (!_foreground ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    _device = event.gamepadId;
    _deviceTimer ??= Timer.periodic(const Duration(milliseconds: 200), (
      _,
    ) async {
      if (_pollPending) return;
      _pollPending = true;
      try {
        final devices = await Gamepads.list();
        final present = devices.any((device) => device.id == _device);
        for (final device in devices) {
          await device.dispose();
        }
        if (!mounted) return;
        if (!present) {
          _stop();
          _deviceTimer?.cancel();
          _deviceTimer = null;
          _device = null;
        }
      } catch (_) {
        if (mounted) _stop();
      } finally {
        _pollPending = false;
      }
    });
    if (event.type == KeyType.button) {
      final key = '${event.gamepadId}:${event.key}';
      if (event.value == 0) {
        _pressed.remove(key);
        return;
      }
      if (!_pressed.add(key)) return;
      final mapping = globalSetting.buttonMapping[event.key];
      if (mapping != null) unawaited(_button(mapping.keyName));
      return;
    }
    final mapping = globalSetting.axisMapping[event.key];
    if (mapping == null || !event.value.isFinite) return;
    var value = event.value;
    if (value.abs() > 1 && mapping.maxValue > 0) value /= mapping.maxValue;
    if (mapping.reverse) value = -value;
    value = value.clamp(-1.0, 1.0).toDouble();
    if (![
      KeyName.leftAxisY,
      KeyName.leftAxisX,
      KeyName.rightAxisX,
    ].contains(mapping.keyName)) {
      return;
    }
    _physicalAxes[mapping.keyName] = RemoteInput.axis(value);
    if (_physicalBlocked) {
      if (_physicalAxes.values.every((axis) => axis == 0)) {
        _physicalBlocked = false;
        _channel?.remote.setInput(const RemoteInput());
      }
      return;
    }
    switch (mapping.keyName) {
      case KeyName.leftAxisY:
        _forward = -value;
        break;
      case KeyName.leftAxisX:
        _lateral = -value;
        break;
      case KeyName.rightAxisX:
        _angular = -value;
        break;
      default:
        return;
    }
    _send();
  }

  Future<void> _button(KeyName key) async {
    if (_buttonPending || _channel == null) return;
    if (![
      KeyName.buttonA,
      KeyName.buttonB,
      KeyName.buttonX,
      KeyName.buttonY,
    ].contains(key)) {
      return;
    }
    if (!_tapGate.confirm(key.name)) {
      showControlToast(
        context,
        key == KeyName.buttonB ? '再次按下B确认紧急停止，机器人可能摔倒，请先扶稳。' : '再次按下确认切换动作',
      );
      return;
    }
    _buttonPending = true;
    _channel?.remote.stop();
    final generation = _inputGeneration;
    try {
      if (!mounted ||
          !_foreground ||
          generation != _inputGeneration ||
          ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      final channel = _channel!;
      final result = key == KeyName.buttonB
          ? await channel.setDampingMode()
          : await (() async {
              final moves = await channel.listMcActions();
              if (!mounted ||
                  !_foreground ||
                  generation != _inputGeneration ||
                  ModalRoute.of(context)?.isCurrent == false) {
                throw StateError('遥控操作已取消');
              }
              final ids = key == KeyName.buttonA
                  ? [1002, 102, 202]
                  : key == KeyName.buttonX
                  ? [1007, 101, 201]
                  : [1012, 103, 203];
              for (final id in ids) {
                for (final move in moves) {
                  if (move.id == id) return channel.setMcAction(move);
                }
              }
              throw StateError('机器人没有对应动作');
            })();
      if (mounted) {
        showControlToast(context, result.message);
      }
    } catch (error) {
      if (mounted) {
        showControlToast(context, '$error');
      }
    } finally {
      _buttonPending = false;
    }
  }

  @override
  void dispose() {
    _channel?.remote.removeListener(_remoteFeedback);
    _channel?.remote.stop();
    WidgetsBinding.instance.removeObserver(this);
    _events?.cancel();
    _deviceTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final portrait = MediaQuery.sizeOf(context).width < 540;
    final movementSize = portrait ? 106.0 : 132.0;
    final scale = portrait ? 0.78 : 1.0;
    final rotationSize = 96.0 * scale;
    return Stack(
      children: [
        Positioned(
          left: portrait ? 14 : 24,
          bottom: 18,
          child: GameJoystick(
            key: const ValueKey('movement-joystick'),
            size: movementSize,
            label: '移动',
            reset: _reset,
            onChanged: (value) {
              _forward = -value.dy;
              _lateral = -value.dx;
              _send();
            },
          ),
        ),
        Positioned(
          right: 12 + 6 * scale,
          bottom: 12 + 16 * scale,
          child: GameJoystick(
            key: const ValueKey('rotation-joystick'),
            size: rotationSize,
            label: '转向',
            horizontal: true,
            reset: _reset,
            onChanged: (value) {
              _angular = -value.dx;
              _send();
            },
          ),
        ),
      ],
    );
  }
}

/// Captures pointer cancel as well as release, including gestures interrupted by
/// sheets or lifecycle changes. Pointer coordinates are normalized, never m/s.
class GameJoystick extends StatefulWidget {
  const GameJoystick({
    super.key,
    required this.size,
    required this.label,
    required this.onChanged,
    this.horizontal = false,
    this.reset = 0,
  });
  final double size;
  final String label;
  final bool horizontal;
  final int reset;
  final ValueChanged<Offset> onChanged;
  @override
  State<GameJoystick> createState() => _GameJoystickState();
}

class _GameJoystickState extends State<GameJoystick> {
  Offset _value = Offset.zero;
  int? _pointer;
  @override
  void didUpdateWidget(covariant GameJoystick oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reset != widget.reset) {
      _value = Offset.zero;
      _pointer = null;
    }
  }

  void _update(PointerEvent event) {
    if (_pointer != event.pointer) return;
    final radius = widget.size * 0.34;
    var delta =
        (event.localPosition - Offset(widget.size / 2, widget.size / 2)) /
        radius;
    if (widget.horizontal) delta = Offset(delta.dx, 0);
    if (delta.distance > 1) delta = delta / delta.distance;
    setState(() => _value = delta);
    widget.onChanged(delta);
  }

  void _end(PointerEvent event) {
    if (_pointer != event.pointer) return;
    _pointer = null;
    setState(() => _value = Offset.zero);
    widget.onChanged(Offset.zero);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        if (_pointer != null) return;
        _pointer = event.pointer;
        widget.onChanged(Offset.zero);
        _update(event);
      },
      onPointerMove: _update,
      onPointerUp: _end,
      onPointerCancel: _end,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: controlSurface(context).withValues(alpha: 0.55),
                border: Border.all(
                  color: controlBorder(context).withValues(alpha: 0.5),
                  width: 1,
                ),
              ),
            ),
            Positioned(
              bottom: 8,
              child: Text(
                widget.label,
                style: TextStyle(
                  fontSize: 10,
                  color: controlMutedForeground(context),
                ),
              ),
            ),
            Transform.translate(
              offset: _value * widget.size * 0.27,
              child: Container(
                width: widget.size * 0.38,
                height: widget.size * 0.38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: controlSelectedSurface(context),
                  border: Border.all(color: controlBorder(context)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.15),
                      blurRadius: 8,
                    ),
                  ],
                ),
                child: Icon(
                  widget.horizontal ? Icons.swap_horiz : Icons.open_with,
                  size: 20,
                  color: controlForeground(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
