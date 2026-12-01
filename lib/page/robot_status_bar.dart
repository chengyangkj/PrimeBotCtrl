import 'package:flutter/material.dart';
import 'package:ros_flutter_gui_app/provider/ros_channel.dart';
import 'package:ros_flutter_gui_app/basic/mc_action.dart';
import 'package:ros_flutter_gui_app/generated/robot_interfaces/aimdk_msgs.dart'
    as aimdk;
import 'battery_status_chip.dart';

class RobotStatusBar extends StatelessWidget {
  const RobotStatusBar({super.key, required this.channel, this.onSpeedChanged});
  final RosChannel channel;
  final ValueChanged<RobotSpeed>? onSpeedChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              colors.surface.withValues(alpha: 0.35),
              colors.surface.withValues(alpha: 0),
            ],
          ),
        ),
        child: DefaultTextStyle.merge(
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w400,
            color: colors.onSurfaceVariant,
          ),
          child: IconTheme(
            data: IconThemeData(size: 12, color: colors.onSurfaceVariant),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 500;
                return Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          children: [
                            ValueListenableBuilder<aimdk.McCommonState?>(
                              valueListenable: channel.mcState,
                              builder: (context, state, _) {
                                final action = state?.actionInfo;
                                final name =
                                    action == null ||
                                            action.currentAction.value == 0
                                        ? '动作 —'
                                        : RobotMove.nameFor(
                                          action.currentAction.value,
                                          action.actionDesc,
                                        );
                                return Tooltip(
                                  message: '当前 MC 动作：$name',
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.sports_martial_arts),
                                      const SizedBox(width: 4),
                                      ConstrainedBox(
                                        constraints: BoxConstraints(
                                          maxWidth: wide ? 130 : 90,
                                        ),
                                        child: Text(
                                          name,
                                          key: const ValueKey(
                                            'current-mc-action',
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                    ],
                                  ),
                                );
                              },
                            ),
                            ValueListenableBuilder<RobotSpeed?>(
                              valueListenable: channel.measuredSpeed,
                              builder: (context, speed, _) {
                                if (speed != null) onSpeedChanged?.call(speed);
                                return Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.speed),
                                    const SizedBox(width: 4),
                                    Text(
                                      '${speed?.vx.toStringAsFixed(2) ?? '—'} m/s',
                                    ),
                                    ...[
                                      const SizedBox(width: 10),
                                      const Icon(Icons.rotate_right),
                                      const SizedBox(width: 4),
                                      Text(
                                        '${speed == null ? '—' : (speed.vw * 180 / 3.141592653589793).toStringAsFixed(1)} °/s',
                                      ),
                                    ],
                                  ],
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    BatteryStatusChip(
                      readings: channel.battery,
                      compact: !wide,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
