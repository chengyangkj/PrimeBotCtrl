import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

enum KeyName {
  None,
  leftAxisX,
  leftAxisY,
  rightAxisX,
  rightAxisY,
  lS,
  rS,
  triggerLeft,
  triggerRight,
  buttonUpDown,
  buttonLeftRight,
  buttonA,
  buttonB,
  buttonX,
  buttonY,
  buttonLB,
  buttonRB,
}

class JoyStickEvent {
  late KeyName keyName;
  bool reverse = false; //是否反转(反转填-1)Q
  double maxValue = 32767;
  double minValue = -32767;
  double value = 0;

  JoyStickEvent(
    this.keyName, {
    this.reverse = false,
    this.maxValue = 32767,
    this.minValue = -32767,
  });
}

class Setting {
  late SharedPreferences prefs;

  // 定义一个映射关系，将Dart中的类名映射到JavaScript中的类名
  Map<String, JoyStickEvent> axisMapping = {
    "AXIS_X": JoyStickEvent(KeyName.leftAxisX),
    "AXIS_Y": JoyStickEvent(KeyName.leftAxisY),
    "AXIS_Z": JoyStickEvent(KeyName.rightAxisX),
    "AXIS_RZ": JoyStickEvent(KeyName.rightAxisY),
    "triggerRight": JoyStickEvent(KeyName.triggerRight),
    "triggerLeft": JoyStickEvent(KeyName.triggerLeft),
    "buttonLeftRight": JoyStickEvent(KeyName.buttonLeftRight),
    "buttonUpDown": JoyStickEvent(KeyName.buttonUpDown),
  };
  Map<String, JoyStickEvent> buttonMapping = {
    "KEYCODE_BUTTON_A": JoyStickEvent(
      KeyName.buttonA,
      maxValue: 1,
      minValue: 0,
      reverse: true,
    ),
    "KEYCODE_BUTTON_B": JoyStickEvent(
      KeyName.buttonB,
      maxValue: 1,
      minValue: 0,
      reverse: true,
    ),
    "KEYCODE_BUTTON_X": JoyStickEvent(
      KeyName.buttonX,
      maxValue: 1,
      minValue: 0,
      reverse: true,
    ),
    "KEYCODE_BUTTON_Y": JoyStickEvent(
      KeyName.buttonY,
      maxValue: 1,
      minValue: 0,
      reverse: true,
    ),
    "KEYCODE_BUTTON_L1": JoyStickEvent(
      KeyName.buttonLB,
      maxValue: 1,
      minValue: 0,
      reverse: true,
    ),
    "KEYCODE_BUTTON_R1": JoyStickEvent(
      KeyName.buttonRB,
      maxValue: 1,
      minValue: 0,
      reverse: true,
    ),
  };

  Future<bool> init() async {
    prefs = await SharedPreferences.getInstance();

    // 获取应用版本
    PackageInfo packageInfo = await PackageInfo.fromPlatform();
    String currentVersion = packageInfo.version;

    if (!prefs.containsKey("version") ||
        prefs.getString("version") != currentVersion) {
      await _initializeDefaults();
      await prefs.setString("version", currentVersion);
    }

    for (final key in [
      'mapTopic',
      'mapMetadataTopic',
      'topologyMapTopic',
      'laserTopic',
      'globalPathTopic',
      'localPathTopic',
      'relocTopic',
      'navGoalTopic',
      'mapFrameName',
      'baseLinkFrameName',
      'navToPoseStatusTopic',
      'navThroughPosesStatusTopic',
      'initPoseTopic',
      'amclPoseTopic',
      'moveBaseTopic',
      'globalPlanTopic',
      'localPlanTopic',
      'globalCostmapTopic',
      'localCostmapTopic',
      'SpeedCtrlTopic',
      'cmdVelTopic',
      'MaxVx',
      'MaxVy',
      'MaxVw',
    ]) {
      await prefs.remove(key);
    }
    await prefs.remove('tempConfig');
    await _migrateImageTopic();
    await _migrateOdometryTopic();

    // 从配置中加载手柄映射
    await _loadGamepadMapping();

    return true;
  }

  //设置语言回调
  late Function(Locale locale) setLanguage;

  Future<void> _loadGamepadMapping() async {
    final mappingStr = prefs.getString('gamepadMapping');
    print(mappingStr);
    if (mappingStr != null) {
      try {
        final mapping = jsonDecode(mappingStr);

        // 清空现有映射
        axisMapping.clear();
        buttonMapping.clear();

        // 加载 axisMapping
        if (mapping['axisMapping'] != null) {
          (mapping['axisMapping'] as Map<String, dynamic>).forEach((
            key,
            value,
          ) {
            final keyName = _parseKeyName(value['keyName']);
            axisMapping[key] = JoyStickEvent(
              keyName,
              maxValue: value['maxValue'] ?? 32767,
              minValue: value['minValue'] ?? -32767,
              reverse: value['reverse'] ?? false,
            );
          });
        }

        // 加载 buttonMapping
        if (mapping['buttonMapping'] != null) {
          (mapping['buttonMapping'] as Map<String, dynamic>).forEach((
            key,
            value,
          ) {
            final keyName = _parseKeyName(value['keyName']);
            buttonMapping[key] = JoyStickEvent(
              keyName,
              maxValue: value['maxValue'] ?? 1,
              minValue: value['minValue'] ?? 0,
              reverse: value['reverse'] ?? true,
            );
          });
        }
      } catch (e) {
        print('Error loading gamepad mapping: $e');
        // 如果加载失败，使用默认映射
        await _resetGamepadMapping();
      }
    }
  }

  KeyName _parseKeyName(String keyNameStr) {
    // 移除 'KeyName.' 前缀
    final enumStr = keyNameStr.replaceAll('KeyName.', '');
    return KeyName.values.firstWhere(
      (e) => e.toString() == 'KeyName.$enumStr',
      orElse: () => KeyName.None,
    );
  }

  Future<void> _saveGamepadMapping() async {
    // 将默认映射保存到配置中
    final mapping = {
      'axisMapping': axisMapping.map(
        (key, value) => MapEntry(key, {
          'keyName': value.keyName.toString(),
          'maxValue': value.maxValue,
          'minValue': value.minValue,
          'reverse': value.reverse,
        }),
      ),
      'buttonMapping': buttonMapping.map(
        (key, value) => MapEntry(key, {
          'keyName': value.keyName.toString(),
          'maxValue': value.maxValue,
          'minValue': value.minValue,
          'reverse': value.reverse,
        }),
      ),
    };
    await prefs.setString('gamepadMapping', jsonEncode(mapping));
  }

  Future<void> _resetGamepadMapping() async {
    axisMapping.clear();
    buttonMapping.clear();

    // 恢复默认的轴映射
    axisMapping.addAll({
      "AXIS_X": JoyStickEvent(KeyName.leftAxisX),
      "AXIS_Y": JoyStickEvent(KeyName.leftAxisY),
      "AXIS_Z": JoyStickEvent(KeyName.rightAxisX),
      "AXIS_RZ": JoyStickEvent(KeyName.rightAxisY),
      "triggerRight": JoyStickEvent(KeyName.triggerRight),
      "triggerLeft": JoyStickEvent(KeyName.triggerLeft),
      "buttonLeftRight": JoyStickEvent(KeyName.buttonLeftRight),
      "buttonUpDown": JoyStickEvent(KeyName.buttonUpDown),
    });

    // 恢复默认的按钮映射
    buttonMapping.addAll({
      "KEYCODE_BUTTON_A": JoyStickEvent(
        KeyName.buttonA,
        maxValue: 1,
        minValue: 0,
        reverse: true,
      ),
      "KEYCODE_BUTTON_B": JoyStickEvent(
        KeyName.buttonB,
        maxValue: 1,
        minValue: 0,
        reverse: true,
      ),
      "KEYCODE_BUTTON_X": JoyStickEvent(
        KeyName.buttonX,
        maxValue: 1,
        minValue: 0,
        reverse: true,
      ),
      "KEYCODE_BUTTON_Y": JoyStickEvent(
        KeyName.buttonY,
        maxValue: 1,
        minValue: 0,
        reverse: true,
      ),
      "KEYCODE_BUTTON_L1": JoyStickEvent(
        KeyName.buttonLB,
        maxValue: 1,
        minValue: 0,
        reverse: true,
      ),
      "KEYCODE_BUTTON_R1": JoyStickEvent(
        KeyName.buttonRB,
        maxValue: 1,
        minValue: 0,
        reverse: true,
      ),
    });

    await _saveGamepadMapping();
  }

  Future<void> _initializeDefaults() async {
    // Keep the user's single configuration when upgrading the app.
    const defaults = <String, String>{
      'OdometryTopic': '/odom',
      'BatteryTopic': '/battery_status',
      'BmsTopic': '/aima/hal/bms/state',
    };
    for (final entry in defaults.entries) {
      if (!prefs.containsKey(entry.key)) {
        await prefs.setString(entry.key, entry.value);
      }
    }
  }

  String get robotIp {
    return prefs.getString("robotIp") ?? "127.0.0.1";
  }

  String get compressedImageTopic =>
      prefs.getString('compressedImageTopic') ?? '/camera/image_raw/compressed';

  Future<void> _migrateImageTopic() async {
    if (!prefs.containsKey('compressedImageTopic')) {
      final previous = prefs.getString('imageTopic')?.trim();
      final topic =
          previous == null || previous.isEmpty
              ? '/camera/image_raw/compressed'
              : previous.endsWith('/compressed')
              ? previous
              : '$previous/compressed';
      await prefs.setString('compressedImageTopic', topic);
    }
    await prefs.remove('imageTopic');
    await prefs.remove('imagePort');
  }

  String get robotPort {
    return prefs.getString("robotPort") ?? "9090";
  }

  static const _robotConnectionHistoryKey = 'robotConnectionHistory';

  List<Uri> get robotConnectionHistory => [
    for (final value in prefs.getStringList(_robotConnectionHistoryKey) ?? [])
      if (Uri.tryParse(value) case final Uri endpoint
          when endpoint.scheme == 'ws' &&
              endpoint.host.isNotEmpty &&
              endpoint.hasPort &&
              endpoint.port >= 1 &&
              endpoint.port <= 65535)
        endpoint,
  ];

  Future<bool> rememberRobotConnection(Uri endpoint) =>
      prefs.setStringList(_robotConnectionHistoryKey, [
        endpoint.toString(),
        for (final previous in robotConnectionHistory)
          if (previous != endpoint) previous.toString(),
      ]);

  String get bmsTopic => prefs.getString('BmsTopic') ?? '/aima/hal/bms/state';

  void setBmsTopic(String topic) {
    prefs.setString('BmsTopic', topic.trim());
  }

  String get batteryTopic {
    return prefs.getString("BatteryTopic") ?? "/battery_status";
  }

  void setBatteryTopic(String topic) {
    prefs.setString('BatteryTopic', topic);
  }

  Future<void> _migrateOdometryTopic() async {
    if (prefs.getBool('odometryDefaultMigrated') == true) return;
    final current = prefs.getString('OdometryTopic');
    if (current == null || current == '/wheel/odometry') {
      await prefs.setString('OdometryTopic', '/odom');
    }
    await prefs.setBool('odometryDefaultMigrated', true);
  }

  String get odomTopic {
    return prefs.getString("OdometryTopic") ?? "/odom";
  }

  void setOdomTopic(String topic) {
    prefs.setString('OdometryTopic', topic);
  }

  // 添加图像设置方法
  Future<void> setCompressedImageTopic(String topic) async {
    await prefs.setString('compressedImageTopic', topic.trim());
  }

  // 基本设置相关方法
  void setRobotIp(String ip) {
    prefs.setString('robotIp', ip);
  }

  void setRobotPort(String port) {
    prefs.setString('robotPort', port);
  }

  bool hasPassedRobotPreflight(Uri endpoint) {
    final raw = prefs.getString('robotPreflightApproval');
    if (raw == null) return false;
    try {
      final record = jsonDecode(raw);
      return record is Map &&
          record['endpoint'] == endpoint.toString() &&
          ['passed', 'skipped'].contains(record['hal']);
    } catch (_) {
      return false;
    }
  }

  Future<bool> rememberRobotPreflight(
    Uri endpoint, {
    required bool halSkipped,
  }) => prefs.setString(
    'robotPreflightApproval',
    jsonEncode({
      'endpoint': endpoint.toString(),
      'hal': halSkipped ? 'skipped' : 'passed',
    }),
  );

  Future<bool> clearRobotPreflight() => prefs.remove('robotPreflightApproval');

  String get obstacleTopic =>
      prefs.getString('obstacleTopic') ?? '/filtered_2d_point_cloud';
  Future<bool> setObstacleTopic(String topic) =>
      prefs.setString('obstacleTopic', topic.trim());
}

Setting globalSetting = Setting();

// 初始化全局配置
Future<bool> initGlobalSetting() async {
  return globalSetting.init();
}
