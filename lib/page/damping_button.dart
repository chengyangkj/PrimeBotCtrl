import 'dart:async';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'control_toast.dart';
import 'package:ros_flutter_gui_app/basic/mc_action.dart';
import 'package:ros_flutter_gui_app/generated/robot_interfaces/aimdk_msgs.dart'
    as aimdk;

class DampingButton extends StatefulWidget {
  const DampingButton({
    super.key,
    required this.sendDamping,
    this.sendPassive,
    this.liveState,
    this.onHoldStarted,
  });
  final Future<McActionFeedback> Function() sendDamping;
  final Future<McActionFeedback> Function()? sendPassive;
  final ValueListenable<aimdk.McCommonState?>? liveState;
  final VoidCallback? onHoldStarted;
  @override
  State<DampingButton> createState() => _DampingButtonState();
}

class _DampingButtonState extends State<DampingButton>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _progress = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  );
  Timer? _completion;
  int? _pointer;
  bool _sending = false, _foreground = true;
  bool _exitEmergencyOnHold = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.of(context)?.isCurrent == false)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _cancel();
      });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) _cancel();
  }

  void _cancel() {
    _pointer = null;
    _completion?.cancel();
    _completion = null;
    if (!_sending) _progress.reset();
  }

  bool _isEmergency(aimdk.McCommonState? state) {
    final action = state?.actionInfo;
    return action != null &&
        (action.currentAction.value == aimdk.McAction.dampingDefault ||
            action.actionDesc.toUpperCase() == 'DAMPING_DEFAULT');
  }

  Future<void> _execute() async {
    if (_sending ||
        _pointer == null ||
        !mounted ||
        !_foreground ||
        ModalRoute.of(context)?.isCurrent == false)
      return;
    _completion = null;
    _progress.value = 1;
    setState(() => _sending = true);
    try {
      final exiting = _exitEmergencyOnHold;
      final send = exiting ? widget.sendPassive : widget.sendDamping;
      if (send == null) throw StateError('退出急停接口不可用');
      final result = await send();
      if (mounted) {
        showControlToast(
          context,
          '${exiting ? '退出急停' : '紧急停止'}：${result.message}',
        );
      }
    } catch (error) {
      if (mounted) showControlToast(context, '操作失败：$error');
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        _cancel();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _completion?.cancel();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final liveState = widget.liveState;
    if (liveState == null) return _buildButton(context, false);
    return ValueListenableBuilder<aimdk.McCommonState?>(
      valueListenable: liveState,
      builder: (context, state, _) =>
          _buildButton(context, _isEmergency(state)),
    );
  }

  Widget _buildButton(BuildContext context, bool isEmergency) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final background = dark ? const Color(0xff7b343c) : const Color(0xffffe3e6);
    final foreground = dark ? const Color(0xffffe8eb) : const Color(0xff962c3e);
    final progressColor = dark
        ? const Color(0xffa24b59)
        : const Color(0xffffb7c1);
    return Semantics(
      button: true,
      label: isEmergency ? '长按1秒退出急停' : '长按1秒紧急停止，机器人可能摔倒',
      enabled: !_sending,
      child: Listener(
        key: const ValueKey('damping-mode-button'),
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          if (_sending || _pointer != null || !_foreground) return;
          _pointer = event.pointer;
          _exitEmergencyOnHold = isEmergency;
          widget.onHoldStarted?.call();
          showControlToast(
            context,
            isEmergency ? '长按1秒退出急停。' : '长按1秒紧急停止，机器人可能摔倒，请先扶稳。',
          );
          _progress.forward(from: 0);
          _completion = Timer(const Duration(seconds: 1), _execute);
        },
        onPointerMove: (event) {
          if (_pointer == event.pointer &&
              !(const Rect.fromLTWH(
                0,
                0,
                100,
                50,
              )).contains(event.localPosition))
            _cancel();
        },
        onPointerUp: (event) {
          if (_pointer == event.pointer) _cancel();
        },
        onPointerCancel: (event) {
          if (_pointer == event.pointer) _cancel();
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            width: 100,
            height: 50,
            child: AnimatedBuilder(
              animation: _progress,
              builder: (context, _) => Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: background),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      key: const ValueKey('damping-hold-progress'),
                      widthFactor: _progress.value,
                      heightFactor: 1,
                      child: ColoredBox(color: progressColor),
                    ),
                  ),
                  Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_sending)
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: foreground,
                            ),
                          )
                        else
                          Icon(
                            Icons.stop_circle_outlined,
                            size: 18,
                            color: foreground,
                          ),
                        const SizedBox(width: 5),
                        Text(
                          isEmergency ? '退出急停' : '紧急停止',
                          style: TextStyle(color: foreground),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
