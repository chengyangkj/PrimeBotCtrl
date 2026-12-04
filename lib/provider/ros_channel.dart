import 'package:ros_flutter_gui_app/service/app_remote_controller.dart';
import 'package:ros_flutter_gui_app/basic/joint_telemetry.dart';
import 'package:ros_flutter_gui_app/basic/body_posture.dart';
import 'package:ros_flutter_gui_app/basic/surface_motion.dart';
import 'package:ros_flutter_gui_app/basic/obstacle_cloud.dart';
import 'package:ros_flutter_gui_app/basic/robot_identity.dart';
import 'package:ros_flutter_gui_app/basic/mc_action.dart';
import 'package:ros_flutter_gui_app/generated/robot_interfaces/aimdk_msgs.dart'
    as aimdk;
import 'package:ros_flutter_gui_app/basic/battery_telemetry.dart';
import 'dart:typed_data';
import 'package:ros_flutter_gui_app/generated/robot_interfaces/generated.dart'
    as robot_interfaces;
import 'package:flutter/material.dart';
import 'package:ros_flutter_gui_app/global/setting.dart';
import 'package:ros2_client/ros2_client.dart' as ros2;
import 'dart:async';

class RobotSpeed {
  double vx;
  double vy;
  double vw;
  RobotSpeed({required this.vx, required this.vy, required this.vw});
}

enum CameraState { disconnected, waiting, streaming, unsupported, error }

class RosChannel {
  ros2.Ros2Client? _client;
  final List<StreamSubscription<ros2.JsonMessage>> _subscriptions = [];
  StreamSubscription<ros2.RosConnectionState>? _stateSubscription;
  StreamSubscription<ros2.RosStatus>? _statusSubscription;
  StreamSubscription<ros2.CompressedImage>? _imageSubscription;
  int _imageGeneration = 0;
  bool _cameraEnabled = false;
  final cameraState = ValueNotifier(CameraState.disconnected);
  final imageTopic = ValueNotifier('/camera/image_raw/compressed');
  int _connectionGeneration = 0;
  bool _disposed = false;
  late ros2.RosPublisher<aimdk.McLocomotionVelocity> _mcVelocityPublisher;
  final joints = JointTelemetry();
  final bodyPosture = BodyPostureTelemetry();
  final surfaceMotion = SurfaceMotion();
  final obstacles = ObstacleCloud();
  final _cloudSubscriptions = <StreamSubscription<ros2.JsonMessage>>[];
  bool _cloudEnabled = false;
  int _cloudGeneration = 0;

  Future<void> setPointCloudEnabled(bool enabled) async {
    if (_cloudEnabled == enabled) return;
    _cloudEnabled = enabled;
    await _updateCloudSubscriptions();
  }

  Future<void> setPointCloudTopic(String topic) async {
    await globalSetting.setObstacleTopic(topic);
    await _updateCloudSubscriptions();
  }

  Future<void> _updateCloudSubscriptions() async {
    final generation = ++_cloudGeneration;
    final previous = List.of(_cloudSubscriptions);
    _cloudSubscriptions.clear();
    for (final sub in previous) {
      await sub.cancel();
    }
    if (generation != _cloudGeneration || _disposed) return;
    obstacles.clear();
    final client = _client;
    if (!_cloudEnabled || client?.isConnected != true) return;
    void subscribe(
      String topic,
      String type,
      ros2.QosProfile qos,
      void Function(Map<String, dynamic>) receive,
    ) {
      _cloudSubscriptions.add(
        client!
            .subscribeJson(
              topic,
              type: type,
              qos: qos,
              throttleRate: topic == globalSetting.obstacleTopic ? 200 : 100,
              queueLength: 1,
              backpressure: ros2.Backpressure.latest,
            )
            .listen(
              (message) {
                if (generation != _cloudGeneration) return;
                try {
                  receive(Map<String, dynamic>.from(message.data));
                } catch (error) {
                  debugPrint('Cannot decode obstacle data: $error');
                }
              },
              onError: (Object error) => debugPrint('Obstacle stream: $error'),
            ),
      );
    }

    subscribe(
      globalSetting.obstacleTopic,
      'sensor_msgs/msg/PointCloud2',
      ros2.QosProfile.sensorData,
      obstacles.receive,
    );
    subscribe(
      '/tf',
      'tf2_msgs/msg/TFMessage',
      ros2.QosProfile.default_,
      obstacles.receiveTransforms,
    );
    subscribe(
      '/tf_static',
      'tf2_msgs/msg/TFMessage',
      ros2.QosProfile.transientLocal,
      (message) => obstacles.receiveTransforms(message, isStatic: true),
    );
  }

  final robotIdentity = ValueNotifier<RobotIdentity?>(null);
  final mcState = ValueNotifier<aimdk.McCommonState?>(null);
  DateTime? _mcStateReceived;
  late final remote = AppRemoteController(
    isConnected: () => _client?.isConnected == true,
    publish: (input) {
      _mcVelocityPublisher.publish(
        aimdk.McLocomotionVelocity(
          header: aimdk.MessageHeader(
            stamp: ros2.RosTime.fromDateTime(DateTime.now()),
          ),
          source: 'app_proxy',
          forwardVelocity: input.forward,
          lateralVelocity: input.lateral,
          angularVelocity: input.angular,
          pitchVelocity: 0,
          level: 0,
        ),
      );
      surfaceMotion.receiveInput(input.forward, input.lateral);
    },
  );

  final battery = ValueNotifier<BatteryTelemetry?>(null);
  Timer? _batteryExpiryTimer;
  DateTime? _lastBmsReceived;
  static const batteryTimeout = Duration(seconds: 15);

  void _clearBattery() {
    _batteryExpiryTimer?.cancel();
    _batteryExpiryTimer = null;
    _lastBmsReceived = null;
    battery.value = null;
  }

  void _receiveBattery(Map<String, dynamic> message, {required bool isBms}) {
    final reading = BatteryTelemetry.fromJson(message, isBms: isBms);
    if (!reading.hasData) return;
    final now = DateTime.now();
    // Use receipt time: this robot publishes a zero timestamp in BMS headers.
    if (!isBms &&
        _lastBmsReceived != null &&
        now.difference(_lastBmsReceived!) < batteryTimeout) {
      return;
    }
    if (isBms) _lastBmsReceived = now;
    battery.value = reading;
    _batteryExpiryTimer?.cancel();
    _batteryExpiryTimer = Timer(batteryTimeout, _clearBattery);
  }

  ValueNotifier<Uint8List> imageData = ValueNotifier(Uint8List(0));
  ValueNotifier<RobotSpeed> robotSpeed_ = ValueNotifier(
    RobotSpeed(vx: 0, vy: 0, vw: 0),
  );
  final measuredSpeed = ValueNotifier<RobotSpeed?>(null);
  Timer? _speedExpiryTimer;
  static const speedTimeout = Duration(seconds: 5);

  void _clearSpeed() {
    _speedExpiryTimer?.cancel();
    _speedExpiryTimer = null;
    measuredSpeed.value = null;
  }

  String url_ = "";
  ros2.RosConnectionState rosConnectState_ =
      ros2.RosConnectionState.disconnected;
  RosChannel({bool autoConnect = true}) {
    ros2.registerStandardMessages();
    robot_interfaces.registerGeneratedMessages();
    if (autoConnect)
      globalSetting.init().then((success) {
        if (success && !_disposed)
          connect("ws://${globalSetting.robotIp}:${globalSetting.robotPort}");
      });
  }

  Future<bool> connect(String url) async {
    if (_disposed) return false;
    final generation = ++_connectionGeneration;
    await _closeClient();
    if (generation != _connectionGeneration) return false;
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !['ws', 'wss'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.port < 1 ||
        uri.port > 65535) {
      return false;
    }
    final client = ros2.Ros2Client(uri);
    _client = client;
    url_ = url;
    _stateSubscription = client.states.listen((state) {
      if (generation != _connectionGeneration) return;
      rosConnectState_ = state;
      if (_cameraEnabled) {
        if (state != ros2.RosConnectionState.connected) {
          imageData.value = Uint8List(0);
          cameraState.value = CameraState.disconnected;
        } else {
          cameraState.value = CameraState.waiting;
        }
      }
      if (state != ros2.RosConnectionState.connected) {
        _clearBattery();
        _clearSpeed();
        obstacles.clear();
        remote.disconnect();
        surfaceMotion.clear();
        mcState.value = null;
        _mcStateReceived = null;
        joints.clear();
        bodyPosture.clear();
        robotIdentity.value = null;
      }
    });
    _statusSubscription = client.status.listen(
      (status) => debugPrint('$status'),
    );
    try {
      await client.connect().timeout(const Duration(seconds: 10));
      if (generation != _connectionGeneration) return false;
      await initChannel();
      return client.isConnected;
    } catch (error) {
      debugPrint('ROS connection failed: $error');
      if (generation == _connectionGeneration) await _closeClient();
      return false;
    }
  }

  void _subscribe(
    String topic,
    String type,
    Future<void> Function(Map<String, dynamic>) callback, {
    ros2.QosProfile qos = ros2.QosProfile.default_,
  }) {
    _subscriptions.add(
      _client!
          .subscribeJson(
            topic,
            type: type,
            qos: qos,
            backpressure: ros2.Backpressure.latest,
          )
          .listen((message) async {
            try {
              await callback(Map<String, dynamic>.from(message.data));
            } catch (error) {
              debugPrint('Cannot decode $topic: $error');
            }
          }, onError: (Object error) => debugPrint('$topic: $error')),
    );
  }

  Future<void> initChannel() async {
    _subscribe(
      globalSetting.odomTopic,
      'nav_msgs/msg/Odometry',
      odomCallback,
      qos: ros2.QosProfile.sensorData,
    );
    _subscribe(
      globalSetting.batteryTopic,
      'sensor_msgs/msg/BatteryState',
      batteryCallback,
      qos: ros2.QosProfile.sensorData,
    );
    _subscribe(
      globalSetting.bmsTopic,
      'aimdk_msgs/msg/Bms',
      bmsCallback,
      qos: ros2.QosProfile.sensorData,
    );
    _mcVelocityPublisher = _client!.advertise<aimdk.McLocomotionVelocity>(
      '/aima/mc/locomotion/velocity',
      perishable: true,
    );
    _subscribe('/aima/mc/common/state', 'aimdk_msgs/msg/McCommonState', (
      message,
    ) async {
      bodyPosture.receive(message);
      final action = message['action_info'];
      if (action is! Map ||
          action['current_action']?['value'] is! num ||
          action['status']?['value'] is! num)
        return;
      final state = aimdk.McCommonState.fromJson(message);
      mcState.value = state;
      _mcStateReceived = DateTime.now();
    }, qos: ros2.QosProfile.sensorData);
    // Subscribe to pose feedback before setting up optional camera and cloud streams.
    _subscribe('/upper_body_joint_states', 'sensor_msgs/msg/JointState', (
      message,
    ) async {
      joints.receive(message);
    }, qos: ros2.QosProfile.sensorData);
    _subscribe('/aima/hal/joint/state', 'aimdk_msgs/msg/JointStateArray', (
      message,
    ) async {
      joints.receive(message, fromHal: true);
    }, qos: ros2.QosProfile.sensorData);
    imageTopic.value = globalSetting.compressedImageTopic;
    await _updateImageSubscription();
    await _updateCloudSubscriptions();
  }

  Future<void> _closeClient() async {
    ++_cloudGeneration;
    final cloudSubscriptions = List.of(_cloudSubscriptions);
    _cloudSubscriptions.clear();
    for (final sub in cloudSubscriptions) {
      await sub.cancel();
    }
    obstacles.clear();
    remote.stop();
    remote.disconnect();
    surfaceMotion.clear();
    mcState.value = null;
    _mcStateReceived = null;
    _clearBattery();
    _clearSpeed();
    joints.clear();
    bodyPosture.clear();
    robotIdentity.value = null;
    final states = _stateSubscription;
    final status = _statusSubscription;
    final subscriptions = List.of(_subscriptions);
    final client = _client;
    final images = _imageSubscription;
    ++_imageGeneration;
    _imageSubscription = null;
    imageData.value = Uint8List(0);
    cameraState.value = CameraState.disconnected;
    _stateSubscription = null;
    _statusSubscription = null;
    _subscriptions.clear();
    _client = null;

    rosConnectState_ = ros2.RosConnectionState.disconnected;
    await images?.cancel();
    await states?.cancel();
    await status?.cancel();
    for (final sub in subscriptions) {
      await sub.cancel();
    }
    await client?.close();
  }

  Future<void> destroyConnection() async {
    ++_connectionGeneration;
    await _closeClient();
  }

  bool get isConnected => _client?.isConnected == true;

  Future<bool> waitForHalJointState({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (joints.hasLiveHal) return true;
    if (_client?.isConnected != true) return false;
    final received = Completer<bool>();
    void check() {
      if (received.isCompleted) return;
      if (joints.hasLiveHal)
        received.complete(true);
      else if (_client?.isConnected != true)
        received.complete(false);
    }

    joints.addListener(check);
    final timer = Timer(timeout, () {
      if (!received.isCompleted) received.complete(false);
    });
    try {
      check();
      return await received.future;
    } finally {
      timer.cancel();
      joints.removeListener(check);
    }
  }

  void dispose() {
    _disposed = true;
    joints.dispose();
    bodyPosture.dispose();
    surfaceMotion.dispose();
    obstacles.dispose();
    unawaited(destroyConnection());
    remote.dispose();
  }

  Future<void> batteryCallback(Map<String, dynamic> message) async {
    _receiveBattery(message, isBms: false);
  }

  Future<void> bmsCallback(Map<String, dynamic> message) async {
    _receiveBattery(message, isBms: true);
  }

  Future<void> odomCallback(Map<String, dynamic> message) async {
    final twist = message['twist']?['twist'];
    final vx = twist?['linear']?['x'];
    final vy = twist?['linear']?['y'];
    final vw = twist?['angular']?['z'];
    if (vx is! num ||
        vy is! num ||
        vw is! num ||
        !vx.isFinite ||
        !vy.isFinite ||
        !vw.isFinite)
      return;
    final speed = RobotSpeed(
      vx: vx.toDouble(),
      vy: vy.toDouble(),
      vw: vw.toDouble(),
    );
    // A new object notifies listeners. Mutating the old value did not rebuild UI.
    robotSpeed_.value = speed;
    measuredSpeed.value = speed;
    surfaceMotion.receiveVelocity(speed.vx, speed.vy);
    _speedExpiryTimer?.cancel();
    _speedExpiryTimer = Timer(speedTimeout, _clearSpeed);
  }

  static const mcServicePrefix = '/aimdk_5Fmsgs/srv';
  bool _mcActionPending = false;

  ros2.Ros2Client _connectedClient() {
    final client = _client;
    if (client == null || !client.isConnected) throw StateError('请先连接机器人');
    return client;
  }

  aimdk.CommonRequest _mcRequest() => aimdk.CommonRequest(
    header: aimdk.RequestHeader(
      stamp: ros2.RosTime.fromDateTime(DateTime.now()),
    ),
  );

  Future<RobotIdentity> getRobotIdentity() async {
    final client = _connectedClient();
    final result = await client
        .callService<aimdk.GetRobotInfoRequest, aimdk.GetRobotInfoResponse>(
          '$mcServicePrefix/GetRobotInfo',
          aimdk.GetRobotInfoRequest(header: _mcRequest()),
          timeout: const Duration(seconds: 3),
        );
    if (!identical(client, _client)) throw StateError('机器人连接已变化');
    if (result.header.header.code != 0) throw StateError('读取机型失败');
    // Retain only identity fields; this response also contains device secrets.
    final identity = RobotIdentity.detect(
      series: result.series,
      name: result.name,
    );
    robotIdentity.value = identity;
    return identity;
  }

  Future<List<RobotMove>> listMcActions() async {
    final result = await _connectedClient()
        .callService<
          aimdk.GetMcAvailableActionsRequest,
          aimdk.GetMcAvailableActionsResponse
        >(
          '$mcServicePrefix/GetMcAvailableActions',
          aimdk.GetMcAvailableActionsRequest(request: _mcRequest()),
          timeout: const Duration(seconds: 5),
        );
    if (result.header.code != 0) {
      throw StateError('获取可用动作失败：${result.header.code}');
    }
    final moves = RobotMove.available(result);
    robotIdentity.value ??= RobotIdentity.detect(moves: moves);
    return moves;
  }

  Future<aimdk.McActionInfo> getMcAction() async {
    if (_client?.isConnected == true &&
        _mcStateReceived != null &&
        DateTime.now().difference(_mcStateReceived!) <
            const Duration(seconds: 2) &&
        mcState.value != null) {
      return mcState.value!.actionInfo;
    }
    final result = await _connectedClient()
        .callService<aimdk.GetMcActionRequest, aimdk.GetMcActionResponse>(
          '$mcServicePrefix/GetMcAction',
          aimdk.GetMcActionRequest(request: _mcRequest()),
          timeout: const Duration(seconds: 5),
        );
    if (result.header.code != 0) {
      throw StateError('获取当前动作失败：${result.header.code}');
    }
    return result.info;
  }

  Future<McActionFeedback> setDampingMode() => setMcAction(
    const RobotMove(aimdk.McAction.dampingDefault, 'DAMPING_DEFAULT', '阻尼模式'),
  );

  Future<McActionFeedback> setMcAction(RobotMove move) async {
    remote.stop();
    return _callMcAction(move);
  }

  Future<McActionFeedback> _callMcAction(RobotMove move) async {
    final client = _connectedClient();
    if (_mcActionPending) throw StateError('上一条动作请求仍在等待响应');
    if (move.id <= 0) throw ArgumentError('无效的动作编号');
    _mcActionPending = true;
    try {
      final response = await client
          .callService<aimdk.SetMcActionRequest, aimdk.SetMcActionResponse>(
            '$mcServicePrefix/SetMcAction',
            aimdk.SetMcActionRequest(
              header: aimdk.RequestHeader(
                stamp: ros2.RosTime.fromDateTime(DateTime.now()),
              ),
              source: 'app_proxy',
              command: aimdk.McActionCommand(
                action: aimdk.McAction(value: move.id),
                actionDesc: move.symbol,
              ),
            ),
            timeout: const Duration(seconds: 8),
          );
      return McActionFeedback.fromResponse(response);
    } finally {
      _mcActionPending = false;
    }
  }

  Future<List<String>> listCompressedImageTopics() async {
    final client = _client;
    if (client == null || !client.isConnected) {
      throw StateError('ROS is disconnected');
    }
    final topics = await client.listTopics(
      timeout: const Duration(seconds: 15),
    );
    if (!identical(client, _client)) throw StateError('ROS connection changed');
    final names =
        topics
            .where(
              (topic) =>
                  topic.type.replaceAll('/msg/', '/') ==
                  'sensor_msgs/CompressedImage',
            )
            .map((topic) => topic.name)
            .toSet()
            .toList()
          ..sort();
    return names;
  }

  Future<void> setImageTopic(String topic) async {
    await globalSetting.setCompressedImageTopic(topic);
    if (_disposed) return;
    imageTopic.value = globalSetting.compressedImageTopic;
    await _updateImageSubscription();
  }

  Future<void> setCameraEnabled(bool enabled) async {
    if (_disposed) return;
    _cameraEnabled = enabled;
    imageTopic.value = globalSetting.compressedImageTopic;
    await _updateImageSubscription();
  }

  Future<void> _updateImageSubscription() async {
    final generation = ++_imageGeneration;
    final previous = _imageSubscription;
    _imageSubscription = null;
    imageData.value = Uint8List(0);
    await previous?.cancel();
    if (_disposed || generation != _imageGeneration) return;
    final client = _client;
    if (!_cameraEnabled || client == null) {
      cameraState.value = CameraState.disconnected;
      return;
    }
    cameraState.value = client.isConnected
        ? CameraState.waiting
        : CameraState.disconnected;
    _imageSubscription = client
        .subscribe<ros2.CompressedImage>(
          imageTopic.value,
          qos: ros2.QosProfile.sensorData,
          queueLength: 1,
          throttleRate: 66,
          backpressure: ros2.Backpressure.latest,
        )
        .listen(
          (message) {
            if (_disposed ||
                generation != _imageGeneration ||
                !client.isConnected) {
              return;
            }
            final bytes = message.data;
            if (bytes.isEmpty) return;
            // compressedDepth has an additional header and needs a separate decoder.
            final jpeg =
                bytes.length >= 3 &&
                bytes[0] == 0xff &&
                bytes[1] == 0xd8 &&
                bytes[2] == 0xff;
            const pngHeader = [137, 80, 78, 71, 13, 10, 26, 10];
            final png =
                bytes.length >= 8 &&
                Iterable.generate(8).every((i) => bytes[i] == pngHeader[i]);
            if (message.format.toLowerCase().contains('compresseddepth') ||
                (!jpeg && !png)) {
              imageData.value = Uint8List(0);
              cameraState.value = CameraState.unsupported;
              return;
            }
            imageData.value = bytes;
            cameraState.value = CameraState.streaming;
          },
          onError: (Object error) {
            if (_disposed || generation != _imageGeneration) return;
            imageData.value = Uint8List(0);
            cameraState.value = CameraState.error;
            debugPrint('Cannot receive camera image: $error');
          },
        );
  }
}
