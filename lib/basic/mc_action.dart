import 'robot_identity.dart';
import 'package:ros_flutter_gui_app/generated/robot_interfaces/aimdk_msgs.dart'
    as aimdk;

/// Labels for the Q-series commands. Runtime availability comes from the robot.
class RobotMove {
  const RobotMove(this.id, this.symbol, this.label, {this.common = false});
  final int id;
  final String symbol;
  final String label;
  final bool common;
  String get key => '$id:$symbol';

  static const qSeries = [
    RobotMove(1007, 'STAND_UP', '站起', common: true),
    RobotMove(201, 'BIPED_STAND_DEFAULT', '站立', common: true),
    RobotMove(1002, 'BIPED_WALK_RUN', '走跑', common: true),
    RobotMove(1012, 'BIPED_BLIND_TERRAIN', '越障', common: true),
    RobotMove(1008, 'LYING_DEFAULT', '躺姿', common: true),
    RobotMove(1001, 'STORE_DEFAULT', '收纳', common: true),
    RobotMove(1016, 'BIPED_TAKE_SEAT', '入座', common: true),
    RobotMove(1017, 'BIPED_LEAVE_SEAT', '离座', common: true),
    RobotMove(1003, 'MIMIC', '模仿动作', common: true),
    RobotMove(1015, 'BIPED_RUN', '跑步', common: true),
    RobotMove(2, 'DAMPING_DEFAULT', '阻尼模式', common: true),
    RobotMove(1, 'PASSIVE_DEFAULT', '被动模式'),
    RobotMove(1009, 'LIE_FACE_DOWN', '俯卧'),
    RobotMove(1010, 'LIE_FACE_UP', '仰躺'),
    RobotMove(200, 'BIPED_RECOVERY', '倒地站起'),
    RobotMove(1004, 'MIMIC_LINKCRAFT', '灵创模仿'),
    RobotMove(1006, 'MIMIC_OPENSOURCE', '开源模仿'),
    RobotMove(1018, 'MIMIC_V2', '模仿 V2'),
    RobotMove(1019, 'MIMIC_OPENSOURCE_V2', '开源模仿 V2'),
    RobotMove(1005, 'BIPED_WHOLE_BODY_CTRL', '全身控制'),
    RobotMove(1014, 'BIPED_CUSTOM_UPPER', '上肢控制'),
    RobotMove(302, 'BIPED_RECORD_UPPER', '上肢录制'),
    RobotMove(1011, 'BIPED_QUIET_WALK', '轻柔步态'),
    RobotMove(1013, 'BIPED_SIT_DOWN', '坐下'),
  ];

  static const quadruped = [
    RobotMove(3, 'QUAD_LIE_DOWN', '四足躺下', common: true),
    RobotMove(10, 'QUADRUPED_TO_BIPED', '四足切换两足形态-常规', common: true),
    RobotMove(11, 'QUADRUPED_TO_BIPED_ROTATE', '四足切换两足形态-带旋转'),
    RobotMove(12, 'QUADRUPED_TO_BIPED_FRONTFLIP', '四足切换双足形态-前空翻'),
    RobotMove(20, 'BIPED_TO_QUADRUPED', '两足切换四足形态-常规', common: true),
    RobotMove(21, 'BIPED_TO_QUADRUPED_ROTATE', '两足切换四足形态-旋转'),
    RobotMove(22, 'BIPED_TO_QUADRUPED_FRONTFLIP', '两足切换四足形态-前空翻'),
    RobotMove(100, 'QUADRUPED_RECOVERY', '倒地四足站起'),
    RobotMove(101, 'QUADRUPED_STAND_DEFAULT', '四足站立模式', common: true),
    RobotMove(102, 'QUADRUPED_LOCOMOTION_DEFAULT', '四足行走/奔跑模式', common: true),
    RobotMove(112, 'QUADRUPED_LOCOMOTION_RUN', '四足奔跑模式'),
    RobotMove(103, 'QUADRUPED_LOCOMOTION_TERRAIN', '四足越障行走模式'),
    RobotMove(104, 'QUADRUPED_LOCOMOTION_BIONIC', '四足仿生模式'),
    RobotMove(105, 'QUADRUPED_LOCOMOTION_FRONTFLIP', '四足前空翻'),
    RobotMove(106, 'QUADRUPED_LOCOMOTION_BACKFLIP', '四足后空翻'),
    RobotMove(107, 'QUADRUPED_LOCOMOTION_HANDSHAKE', '四足握手', common: true),
    RobotMove(108, 'QUADRUPED_LOCOMOTION_SIT', '四足坐下'),
    RobotMove(109, 'QUADRUPED_LOCOMOTION_DANCE', '四足跳舞', common: true),
    RobotMove(110, 'QUADRUPED_GET_DOWN_DEFAULT', '四足趴下', common: true),
    RobotMove(111, 'QUADRUPED_SIT_DOWN_DEFAULT', '四足坐下', common: true),
    RobotMove(113, 'QUADRUPED_LOCOMOTION_PRIDE', '四足骄傲'),
    RobotMove(114, 'QUADRUPED_LOCOMOTION_PLEASURE', '四足愉快'),
    RobotMove(115, 'QUADRUPED_READY_STAND_DEFAULT', '四足准备站立'),
    RobotMove(116, 'QUADRUPED_LOCOMOTION_JUMP', '四足跳跃'),
    RobotMove(117, 'QUADRUPED_LOCOMOTION_STRETCH', '四足伸展', common: true),
    RobotMove(118, 'QUADRUPED_PUSH_UP', '四足俯卧撑'),
    RobotMove(119, 'QUADRUPED_MIMIC', '四足模仿动作'),
    RobotMove(120, 'QUADRUPED_CROUCH_DEFAULT', '四足蜷缩'),
    RobotMove(121, 'QUADRUPED_LOCOMOTION_STEP', '四足踏步模式'),
    RobotMove(122, 'QUADRUPED_STAND_REVERSE_DEFAULT', '四足前肢手臂反轴站立'),
    RobotMove(123, 'QUADRUPED_LOCOMOTION_REVERSE_DEFAULT', '四足反向行走模式'),
    RobotMove(124, 'QUADRUPED_BODY_ADJUST_DEFAULT', '四足姿态调整'),
  ];

  static const biped = [
    RobotMove(200, 'BIPED_RECOVERY', '倒地两足站起', common: true),
    RobotMove(201, 'BIPED_STAND_DEFAULT', '两足站立模式', common: true),
    RobotMove(202, 'BIPED_LOCOMOTION_DEFAULT', '两足行走/奔跑模式', common: true),
    RobotMove(203, 'BIPED_LOCOMOTION_TERRAIN', '两足越障行走模式', common: true),
    RobotMove(206, 'BIPED_LOCOMOTION_MOONWALK', '双足太空步', common: true),
    RobotMove(207, 'BIPED_LOCOMOTION_RUN', '双足奔跑模式', common: true),
    RobotMove(208, 'BIPED_MIMIC', '双足模仿动作'),
    RobotMove(300, 'BIPED_LOCOMOTION_WBC', '双足全身控制模式'),
    RobotMove(301, 'BIPED_LOCOMOTION_ANIMATION', '双足动画控制模式'),
    RobotMove(302, 'BIPED_RECORD_UPPER', '双足控制上肢录制模式'),
    RobotMove(303, 'BIPED_GIMBAL', '双足 gimbal 轨迹移动模式'),
    RobotMove(304, 'BIPED_NPZ_MIMIC', '双足 npz 模仿'),
    RobotMove(305, 'BIPED_LOCOMOTION_WBCDANCE', '双足小彩旗'),
  ];

  static List<RobotMove> catalog(RobotFamily family) => switch (family) {
    RobotFamily.quadruped => [...quadruped, ...biped, ...qSeries],
    RobotFamily.biped => [...biped, ...quadruped, ...qSeries],
    _ => [...qSeries, ...quadruped, ...biped],
  };

  static String nameFor(int id, String description) {
    for (final move in catalog(RobotFamily.unknown)) {
      if (move.id == id &&
          (description.isEmpty || move.symbol == description)) {
        return move.label;
      }
    }
    return description.isEmpty ? '动作 $id' : description;
  }

  static List<RobotMove> available(
    aimdk.GetMcAvailableActionsResponse response,
  ) {
    final raw = response.commands
        .map(
          (command) => RobotMove(
            command.action.value,
            command.actionDesc,
            command.actionDesc,
          ),
        )
        .toList();
    final family = RobotIdentity.detect(moves: raw).family;
    final choices = catalog(family);
    final commands = response.commands.isNotEmpty
        ? response.commands
        : [
            for (final move in choices)
              if (response.actions.contains(move.symbol))
                aimdk.McActionCommand(
                  action: aimdk.McAction(value: move.id),
                  actionDesc: move.symbol,
                ),
          ];
    final result = <String, RobotMove>{};
    for (final command in commands) {
      // Zero-valued diagnostic commands have no executable action enum.
      if (command.action.value <= 0) continue;
      RobotMove? known;
      for (final move in choices) {
        if (move.id == command.action.value &&
            move.symbol == command.actionDesc) {
          known = move;
          break;
        }
      }
      final move = RobotMove(
        command.action.value,
        command.actionDesc,
        known?.label ?? nameFor(command.action.value, command.actionDesc),
        common: known?.common ?? false,
      );
      result[move.key] = move;
    }
    final order = {
      for (var i = choices.length - 1; i >= 0; i--) choices[i].symbol: i,
    };
    return result.values.toList()..sort(
      (a, b) => (order[a.symbol] ?? 999).compareTo(order[b.symbol] ?? 999),
    );
  }
}

class McActionFeedback {
  const McActionFeedback({
    required this.accepted,
    required this.message,
    this.taskId,
  });
  final bool accepted;
  final String message;
  final int? taskId;

  factory McActionFeedback.fromResponse(aimdk.SetMcActionResponse result) {
    final response = result.response;
    final state = response.state;
    final accepted =
        response.header.code == 0 &&
        [
          aimdk.CommonState.success,
          aimdk.CommonState.pending,
          aimdk.CommonState.created,
          aimdk.CommonState.running,
        ].contains(state.value);
    if (accepted) {
      return McActionFeedback(
        accepted: true,
        message: state.value == aimdk.CommonState.success ? '请求成功' : '请求已接收',
        taskId: response.taskId,
      );
    }
    const reasons = {
      1: '机器人正在开箱',
      2: '机器人正在自检',
      3: '机器人正在关机',
      4: '当前形态不支持',
      5: '电量过低',
      6: '机器人正在充电',
      7: '动作不在白名单',
      8: '机器人硬件故障',
      9: '当前模式不支持',
      15: '其他任务正在运行',
      16: '机器人已处于目标状态',
      17: '未找到动作',
      18: '没有可用技能',
      19: '需要处于双足站立状态',
      20: '当前动作不匹配',
      21: '当前动作无法切换',
      22: '当前姿态无法切换',
      23: '没有匹配的技能',
      24: '室内模式不支持',
      25: '动作配置未就绪',
      26: '当前机型不支持',
      27: '机器人正在起立',
      28: '当前动画不可打断',
      29: '动画编号无效',
      30: '当前状态不满足动作条件',
    };
    return McActionFeedback(
      accepted: false,
      message:
          reasons[state.reason] ??
          '请求未成功（返回码 ${response.header.code}，状态 ${state.value}，原因 ${state.reason}）',
    );
  }
}
