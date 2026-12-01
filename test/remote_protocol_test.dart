import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ros_flutter_gui_app/global/setting.dart';
import 'package:ros_flutter_gui_app/provider/ros_channel.dart';
import 'package:ros_flutter_gui_app/service/app_remote_controller.dart';

Future<void> until(bool Function() check) async {
  final end = DateTime.now().add(const Duration(seconds: 3));
  while (!check()) {
    if (DateTime.now().isAfter(end)) fail('Timed out');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'bridge wire directly publishes app_proxy MC velocity without any mode service',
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
      final messages = <Map<String, dynamic>>[];
      WebSocket? socket;
      server.listen((request) async {
        socket = await WebSocketTransformer.upgrade(request);
        socket!.listen((raw) {
          messages.add(jsonDecode(raw as String) as Map<String, dynamic>);
        });
      });
      Iterable<Map<String, dynamic>> velocity() => messages.where(
        (m) =>
            m['op'] == 'publish' &&
            m['topic'] == '/aima/mc/locomotion/velocity',
      );
      try {
        expect(await channel.connect('ws://127.0.0.1:${server.port}'), isTrue);
        channel.remote.setInput(const RemoteInput());
        channel.remote.setInput(RemoteInput.normalized(0.1, 0.2, -0.3));
        await until(() => velocity().length >= 3);
        expect(
          messages.where(
            (m) =>
                m['op'] == 'call_service' &&
                ((m['service'] as String).endsWith('/SetMcAction') ||
                    (m['service'] as String).endsWith(
                      '/GetMcAvailableActions',
                    )),
          ),
          isEmpty,
        );
        // A non-walking state must not introduce an implicit mode gate.
        socket!.add(
          jsonEncode({
            'op': 'publish',
            'topic': '/aima/mc/common/state',
            'msg': {
              'action_info': {
                'current_action': {'value': 1},
                'status': {'value': 200},
              },
            },
          }),
        );
        await until(() => velocity().length >= 5);
        expect(channel.remote.phase, RemotePhase.driving);
        final msg = velocity().first['msg'];
        expect(msg['source'], 'app_proxy');
        expect(msg['forward_velocity'], 0.1);
        expect(msg['lateral_velocity'], 0.2);
        expect(msg['angular_velocity'], -0.3);
        expect(msg['pitch_velocity'], 0);
        expect(msg['level'], 0);
        expect(
          messages.where(
            (m) => m['op'] == 'publish' && m['topic'] == '/cmd_vel',
          ),
          isEmpty,
        );
        final count = velocity().length;
        channel.remote.setInput(const RemoteInput());
        await until(() => velocity().length >= count + 6);
        expect(
          velocity()
              .skip(count)
              .every(
                (m) =>
                    m['msg']['forward_velocity'] == 0 &&
                    m['msg']['angular_velocity'] == 0,
              ),
          isTrue,
        );
      } finally {
        await channel.destroyConnection();
        channel.dispose();
        await socket?.close();
        await server.close(force: true);
      }
    },
  );
}
