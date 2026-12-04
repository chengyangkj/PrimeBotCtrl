import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ros_flutter_gui_app/service/app_remote_controller.dart';
import 'package:ros_flutter_gui_app/global/setting.dart';
import 'package:ros_flutter_gui_app/provider/ros_channel.dart';

Future<void> waitUntil(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline))
      fail('Timed out waiting for bridge traffic');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late HttpServer server;
  late RosChannel channel;
  late List<WebSocket> sockets;
  late List<Map<String, dynamic>> messages;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Primebot',
      packageName: 'primebot',
      version: 'test',
      buildNumber: '1',
      buildSignature: '',
    );
    await globalSetting.init();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    sockets = [];
    messages = [];
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      sockets.add(socket);
      socket.listen((data) {
        final message = jsonDecode(data as String) as Map<String, dynamic>;
        messages.add(message);
        if (message['op'] == 'call_service' &&
            message['service'] == '/rosapi/topics') {
          socket.add(
            jsonEncode({
              'op': 'service_response',
              'service': '/rosapi/topics',
              'id': message['id'],
              'result': true,
              'values': {
                'topics': [
                  '/camera/rear/compressed',
                  '/scan',
                  '/camera/front/compressed',
                  '/camera/raw',
                  '/camera/rear/compressed',
                ],
                'types': [
                  'sensor_msgs/msg/CompressedImage',
                  'sensor_msgs/msg/LaserScan',
                  'sensor_msgs/CompressedImage',
                  'sensor_msgs/msg/Image',
                  'sensor_msgs/msg/CompressedImage',
                ],
              },
            }),
          );
        }
      });
    });
    channel = RosChannel(autoConnect: false);
  });

  tearDown(() async {
    await channel.destroyConnection();
    channel.dispose();
    for (final socket in sockets) {
      await socket.close();
    }
    await server.close(force: true);
  });

  test(
    'preflight requires valid HAL data rather than upper-body or empty samples',
    () async {
      expect(await channel.connect('ws://127.0.0.1:${server.port}'), true);
      await waitUntil(() => sockets.isNotEmpty);
      sockets.first.add(
        jsonEncode({
          'op': 'publish',
          'topic': '/upper_body_joint_states',
          'msg': {
            'name': ['left_elbow_joint'],
            'position': [0.5],
          },
        }),
      );
      await waitUntil(() => channel.joints.positions.isNotEmpty);
      expect(channel.joints.hasLiveHal, false);
      sockets.first.add(
        jsonEncode({
          'op': 'publish',
          'topic': '/aima/hal/joint/state',
          'msg': {'joints': []},
        }),
      );
      expect(
        await channel.waitForHalJointState(
          timeout: const Duration(milliseconds: 80),
        ),
        false,
      );
      final waiting = channel.waitForHalJointState(
        timeout: const Duration(seconds: 1),
      );
      sockets.first.add(
        jsonEncode({
          'op': 'publish',
          'topic': '/aima/hal/joint/state',
          'msg': {
            'joints': [
              {'name': 'left_knee_joint', 'position': 0.4},
            ],
          },
        }),
      );
      expect(await waiting, true);
      expect(channel.joints.hasLiveHal, true);
      await channel.destroyConnection();
      expect(channel.joints.hasLiveHal, false);
      expect(await channel.waitForHalJointState(), false);
    },
  );

  test(
    'legacy default odometry migrates while custom topics are preserved',
    () async {
      SharedPreferences.setMockInitialValues({
        'OdometryTopic': '/wheel/odometry',
      });
      await globalSetting.init();
      expect(globalSetting.odomTopic, '/odom');
      globalSetting.setOdomTopic('/wheel/odometry');
      await globalSetting.init();
      expect(globalSetting.odomTopic, '/wheel/odometry');
      SharedPreferences.setMockInitialValues({
        'OdometryTopic': '/custom/feedback',
      });
      await globalSetting.init();
      expect(globalSetting.odomTopic, '/custom/feedback');
    },
  );

  test(
    'ROS 2 topics use correct types and QoS, receive data and publish epoch timestamps',
    () async {
      expect(await channel.connect('ws://127.0.0.1:${server.port}'), isTrue);
      await waitUntil(
        () => messages.where((m) => m['op'] == 'advertise').length == 1,
      );
      final subscriptions = messages
          .where((m) => m['op'] == 'subscribe')
          .toList();
      expect(
        subscriptions.any(
          (m) => [
            'nav_msgs/msg/OccupancyGrid',
            'sensor_msgs/msg/LaserScan',
            'nav_msgs/msg/Path',
            'tf2_msgs/msg/TFMessage',
          ].contains(m['type']),
        ),
        isFalse,
      );
      final joint = subscriptions.firstWhere(
        (m) => m['topic'] == '/aima/hal/joint/state',
      );
      expect(joint['type'], 'aimdk_msgs/msg/JointStateArray');
      expect(joint['qos']['reliability'], 'best_effort');
      final upper = subscriptions.firstWhere(
        (m) => m['topic'] == '/upper_body_joint_states',
      );
      expect(upper['type'], 'sensor_msgs/msg/JointState');
      expect(upper['qos']['reliability'], 'best_effort');
      expect(
        subscriptions
            .where((m) => (m['topic'] as String).contains('joint'))
            .length,
        2,
      );
      expect(subscriptions.any((m) => m['topic'] == '/joint_states'), false);
      sockets.single.add(
        jsonEncode({
          'op': 'publish',
          'topic': globalSetting.batteryTopic,
          'msg': {'percentage': 0.6},
        }),
      );
      await waitUntil(() => channel.battery.value?.percentage == 60);
      channel.remote.setInput(const RemoteInput());
      channel.remote.setInput(RemoteInput.normalized(0.1, 0, 0));
      await waitUntil(() => messages.any((m) => m['op'] == 'publish'));
      final goal = messages.lastWhere((m) => m['op'] == 'publish')['msg'];
      expect(
        goal['header']['stamp']['sec'],
        closeTo(DateTime.now().millisecondsSinceEpoch ~/ 1000, 2),
      );
      expect(
        goal['header']['stamp']['nanosec'],
        inInclusiveRange(0, 999999999),
      );
      expect(goal['header']['stamp'].containsKey('secs'), isFalse);
    },
  );

  test(
    'BMS receives actual units, takes precedence, and clears on disconnect',
    () async {
      expect(channel.battery.value, isNull);
      expect(await channel.connect('ws://127.0.0.1:${server.port}'), isTrue);
      await waitUntil(
        () => messages.where((m) => m['op'] == 'subscribe').length == 6,
      );
      final subscription = messages.firstWhere(
        (m) => m['op'] == 'subscribe' && m['topic'] == globalSetting.bmsTopic,
      );
      expect(subscription['type'], 'aimdk_msgs/msg/Bms');
      expect(subscription['qos']['reliability'], 'best_effort');
      sockets.single.add(
        jsonEncode({
          'op': 'publish',
          'topic': globalSetting.bmsTopic,
          'msg': {
            'remaining_capacity_percentage': 100,
            'voltage': 53810,
            'current': -40,
            'temperature': 46.0,
            'remaining_capacity': 4628,
            'cycle_count': 9,
          },
        }),
      );
      await waitUntil(() => channel.battery.value?.isBms == true);
      final reading = channel.battery.value!;
      expect(reading.percentage, 100);
      expect(reading.voltage, closeTo(53.81, 0.0001));
      expect(reading.current, closeTo(-0.04, 0.0001));
      expect(reading.temperature, 46);
      expect(reading.remainingCapacity, 4628);
      await channel.batteryCallback({'percentage': 0.2});
      expect(channel.battery.value, same(reading));
      await sockets.single.close();
      await waitUntil(() => channel.battery.value == null);
    },
  );

  test(
    'repeated connects replace subscriptions and stop manual control',
    () async {
      final url = 'ws://127.0.0.1:${server.port}';
      expect(await channel.connect(url), isTrue);
      channel.remote.setInput(const RemoteInput());
      channel.remote.setInput(RemoteInput.normalized(0.1, 0, 0));
      expect(channel.remote.phase, RemotePhase.driving);
      expect(await channel.connect(url), isTrue);
      expect(channel.remote.phase, RemotePhase.idle);
      await waitUntil(() => sockets.length == 2);
      await waitUntil(
        () => messages.where((m) => m['op'] == 'subscribe').length == 12,
      );
      expect(sockets.first.readyState, WebSocket.closed);
    },
  );

  test(
    'compressed camera uses ROS bridge and handles base64 and byte arrays',
    () async {
      await channel.setCameraEnabled(true);
      expect(await channel.connect('ws://127.0.0.1:${server.port}'), isTrue);
      await waitUntil(
        () =>
            messages.any((m) => m['type'] == 'sensor_msgs/msg/CompressedImage'),
      );
      final subscription = messages.firstWhere(
        (m) => m['type'] == 'sensor_msgs/msg/CompressedImage',
      );
      expect(subscription['topic'], '/camera/image_raw/compressed');
      expect(subscription['qos']['reliability'], 'best_effort');
      expect(subscription['queue_length'], 1);
      final png = File('test/fixtures/camera.png').readAsBytesSync();
      sockets.single.add(
        jsonEncode({
          'op': 'publish',
          'topic': subscription['topic'],
          'msg': {'format': 'rgb8; png compressed', 'data': base64Encode(png)},
        }),
      );
      await waitUntil(() => channel.cameraState.value == CameraState.streaming);
      expect(channel.imageData.value, png);
      final jpeg = [255, 216, 255, 224, 0, 0];
      sockets.single.add(
        jsonEncode({
          'op': 'publish',
          'topic': subscription['topic'],
          'msg': {'format': 'jpeg', 'data': jpeg},
        }),
      );
      await waitUntil(() => channel.imageData.value.length == jpeg.length);
      expect(channel.imageData.value, jpeg);
      sockets.single.add(
        jsonEncode({
          'op': 'publish',
          'topic': subscription['topic'],
          'msg': {
            'format': '16UC1; compressedDepth png',
            'data': base64Encode(png),
          },
        }),
      );
      await waitUntil(
        () => channel.cameraState.value == CameraState.unsupported,
      );
      expect(channel.imageData.value, isEmpty);
    },
  );

  test('HAL replaces the upper body pose without Get calls', () async {
    expect(await channel.connect('ws://127.0.0.1:${server.port}'), true);
    await waitUntil(
      () => messages.where((m) => m['op'] == 'subscribe').length == 6,
    );
    sockets.single.add(
      jsonEncode({
        'op': 'publish',
        'topic': '/upper_body_joint_states',
        'msg': {
          'name': ['left_elbow_joint', 'right_elbow_joint'],
          'position': [0.9, 0.6],
        },
      }),
    );
    await waitUntil(() => channel.joints.positions['leftelbow'] == 0.9);
    sockets.single.add(
      jsonEncode({
        'op': 'publish',
        'topic': '/aima/hal/joint/state',
        'msg': {
          'joints': [
            {'name': 'left_knee_joint', 'position': 0.7},
            {'name': 'left_elbow_joint', 'position': 1.2},
          ],
        },
      }),
    );
    await waitUntil(() => channel.joints.positions['leftknee'] == 0.7);
    expect(channel.joints.positions['leftelbow'], 1.2);
    expect(channel.joints.positions.containsKey('rightelbow'), false);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(messages.where((m) => m['op'] == 'call_service'), isEmpty);
  });

  test(
    'body posture arrives through existing state topic and clears on disconnect',
    () async {
      expect(await channel.connect('ws://127.0.0.1:${server.port}'), true);
      await waitUntil(
        () => messages.any(
          (m) =>
              m['op'] == 'subscribe' && m['topic'] == '/aima/mc/common/state',
        ),
      );
      sockets.last.add(
        jsonEncode({
          'op': 'publish',
          'topic': '/aima/mc/common/state',
          'msg': {
            'posture': {'roll': 0.24, 'pitch': -1.4081, 'yaw': 3.1192},
            'is_fallen': false,
            'action_info': {
              'current_action': {'value': 1},
              'status': {'value': 100},
            },
          },
        }),
      );
      await waitUntil(() => channel.bodyPosture.value != null);
      expect(channel.bodyPosture.value!.pitch, -1.4081);
      expect(channel.bodyPosture.value!.yaw, 3.1192);
      expect(channel.bodyPosture.value!.lying, false);
      await channel.destroyConnection();
      expect(channel.bodyPosture.value, isNull);
    },
  );

  test('point cloud subscriptions are optional and stop when hidden', () async {
    expect(await channel.connect('ws://127.0.0.1:${server.port}'), true);
    await channel.setPointCloudEnabled(true);
    await waitUntil(
      () => messages.where((m) => m['op'] == 'subscribe').length == 9,
    );
    expect(
      messages.any(
        (m) =>
            m['topic'] == globalSetting.obstacleTopic &&
            m['type'] == 'sensor_msgs/msg/PointCloud2',
      ),
      true,
    );
    expect(
      messages.any(
        (m) =>
            m['topic'] == '/tf_static' &&
            m['qos']['durability'] == 'transient_local',
      ),
      true,
    );
    await channel.setPointCloudEnabled(false);
    await waitUntil(
      () => messages.where((m) => m['op'] == 'unsubscribe').length == 3,
    );
    expect(messages.where((m) => m['op'] == 'call_service'), isEmpty);
  });

  test('queries ROS topics and only offers compressed images', () async {
    expect(await channel.connect('ws://127.0.0.1:${server.port}'), isTrue);
    expect(await channel.listCompressedImageTopics(), [
      '/camera/front/compressed',
      '/camera/rear/compressed',
    ]);
    expect(
      messages.any(
        (m) => m['op'] == 'call_service' && m['service'] == '/rosapi/topics',
      ),
      isTrue,
    );
  });

  test(
    'switching image topics persists, removes old subscription and clears stale frames',
    () async {
      await channel.setCameraEnabled(true);
      final url = 'ws://127.0.0.1:${server.port}';
      expect(await channel.connect(url), isTrue);
      final oldTopic = globalSetting.compressedImageTopic;
      final png = File('test/fixtures/camera.png').readAsBytesSync();
      sockets.single.add(
        jsonEncode({
          'op': 'publish',
          'topic': oldTopic,
          'msg': {'format': 'png', 'data': base64Encode(png)},
        }),
      );
      await waitUntil(() => channel.imageData.value.isNotEmpty);
      await channel.setImageTopic('/camera/selected/compressed');
      expect(channel.imageData.value, isEmpty);
      expect(
        (await SharedPreferences.getInstance()).getString(
          'compressedImageTopic',
        ),
        '/camera/selected/compressed',
      );
      await waitUntil(
        () => messages.any(
          (m) => m['op'] == 'unsubscribe' && m['topic'] == oldTopic,
        ),
      );
      await waitUntil(
        () => messages.any(
          (m) =>
              m['op'] == 'subscribe' &&
              m['topic'] == '/camera/selected/compressed',
        ),
      );
      sockets.single.add(
        jsonEncode({
          'op': 'publish',
          'topic': oldTopic,
          'msg': {'format': 'png', 'data': base64Encode(png)},
        }),
      );
      sockets.single.add(
        jsonEncode({
          'op': 'publish',
          'topic': '/camera/selected/compressed',
          'msg': {
            'format': 'jpeg',
            'data': [255, 216, 255],
          },
        }),
      );
      await waitUntil(() => channel.cameraState.value == CameraState.streaming);
      expect(channel.imageData.value, [255, 216, 255]);
      expect(await channel.connect(url), isTrue);
      expect(channel.imageData.value, isEmpty);
      await waitUntil(
        () =>
            messages
                .where(
                  (m) =>
                      m['op'] == 'subscribe' &&
                      m['topic'] == '/camera/selected/compressed',
                )
                .length ==
            2,
      );
      await channel.setCameraEnabled(false);
      await waitUntil(
        () => messages.any(
          (m) =>
              m['op'] == 'unsubscribe' &&
              m['topic'] == '/camera/selected/compressed',
        ),
      );
      expect(channel.imageData.value, isEmpty);
      await globalSetting.init();
      expect(globalSetting.compressedImageTopic, '/camera/selected/compressed');
    },
  );

  test(
    'legacy HTTP image topics migrate once without overwriting later choices',
    () async {
      SharedPreferences.setMockInitialValues({
        'imageTopic': '/old/image_raw',
        'imagePort': '8081',
      });
      await globalSetting.init();
      expect(globalSetting.compressedImageTopic, '/old/image_raw/compressed');
      await globalSetting.setCompressedImageTopic('/custom/topic');
      await globalSetting.init();
      expect(globalSetting.compressedImageTopic, '/custom/topic');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('imageTopic'), isFalse);
      expect(prefs.containsKey('imagePort'), isFalse);
    },
  );

  test('invalid addresses fail without starting a connection', () async {
    expect(await channel.connect('http://127.0.0.1:9090'), isFalse);
    expect(await channel.connect('ws://127.0.0.1:0'), isFalse);
    expect(sockets, isEmpty);
  });
}
