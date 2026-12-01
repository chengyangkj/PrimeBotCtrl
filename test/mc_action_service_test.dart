import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ros_flutter_gui_app/basic/mc_action.dart';
import 'package:ros_flutter_gui_app/basic/robot_identity.dart';
import 'package:ros_flutter_gui_app/global/setting.dart';
import 'package:ros_flutter_gui_app/provider/ros_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'action services use generated wire shape and reject concurrent commands',
    () async {
      SharedPreferences.setMockInitialValues({});
      PackageInfo.setMockInitialValues(
        appName: 'test',
        packageName: 'test',
        version: 'test',
        buildNumber: '1',
        buildSignature: '',
      );
      await globalSetting.init();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final channel = RosChannel(autoConnect: false);
      final received = Completer<Map<String, dynamic>>();
      final connected = Completer<WebSocket>();
      server.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        connected.complete(socket);
        socket.listen((raw) {
          final message = jsonDecode(raw as String) as Map<String, dynamic>;
          if (message['op'] != 'call_service') return;
          final service = message['service'] as String;
          if (service.endsWith('/SetMcAction')) {
            received.complete(message);
            return;
          }
          final values =
              service.endsWith('/GetRobotInfo')
                  ? {
                    'header': {
                      'header': {'code': 0},
                    },
                    'series': 'Q2',
                    'name': 'test',
                    'secret': 'ignored-fixture',
                  }
                  : service.endsWith('/GetMcAvailableActions')
                  ? {
                    'header': {'code': 0},
                    'commands': [
                      {
                        'action': {'value': 1007},
                        'action_desc': 'STAND_UP',
                      },
                    ],
                  }
                  : {
                    'header': {'code': 0},
                    'info': {
                      'current_action': {'value': 1},
                      'action_desc': 'PASSIVE_DEFAULT',
                    },
                  };
          socket.add(
            jsonEncode({
              'op': 'service_response',
              'service': service,
              'id': message['id'],
              'result': true,
              'values': values,
            }),
          );
        });
      });
      try {
        expect(await channel.connect('ws://127.0.0.1:${server.port}'), isTrue);
        expect((await channel.listMcActions()).single.id, 1007);
        expect((await channel.getMcAction()).currentAction.value, 1);
        final identity = await channel.getRobotIdentity();
        expect(identity.series, 'Q2');
        expect(identity.family, RobotFamily.qSeries);
        final pending = channel.setDampingMode();
        final message = await received.future.timeout(
          const Duration(seconds: 3),
        );
        expect(message['service'], '/aimdk_5Fmsgs/srv/SetMcAction');
        expect(message['type'], 'aimdk_msgs/srv/SetMcAction');
        expect(message['args']['source'], 'app_proxy');
        expect(message['args']['command'], {
          'action': {'value': 2},
          'action_desc': 'DAMPING_DEFAULT',
        });
        expect(
          message['args']['header']['stamp']['sec'],
          closeTo(DateTime.now().millisecondsSinceEpoch ~/ 1000, 2),
        );
        await expectLater(
          channel.setMcAction(RobotMove.qSeries[1]),
          throwsStateError,
        );
        (await connected.future).add(
          jsonEncode({
            'op': 'service_response',
            'service': message['service'],
            'id': message['id'],
            'result': true,
            'values': {
              'response': {
                'header': {'code': 0},
                'task_id': 42,
                'state': {'value': 300, 'reason': 0},
              },
            },
          }),
        );
        final result = await pending;
        expect(result.accepted, isTrue);
        expect(result.taskId, 42);
      } finally {
        await channel.destroyConnection();
        channel.dispose();
        if (connected.isCompleted) await (await connected.future).close();
        await server.close(force: true);
      }
      await expectLater(
        channel.setMcAction(RobotMove.qSeries.first),
        throwsStateError,
      );
    },
  );
}
