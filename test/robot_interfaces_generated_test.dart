import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:ros2_client/ros2_client.dart' as ros2;
import 'package:ros_flutter_gui_app/generated/robot_interfaces/aimdk_msgs.dart'
    as aimdk;
import 'package:ros_flutter_gui_app/generated/robot_interfaces/generated.dart'
    as generated;

void main() {
  setUp(() {
    ros2.registerStandardMessages();
    generated.registerGeneratedMessages();
  });

  test('all robot message and service definitions have registered codecs', () {
    final manifest =
        jsonDecode(
              File('tool/robot_interfaces_manifest.json').readAsStringSync(),
            )
            as Map<String, dynamic>;
    final messages = (manifest['messages'] as List).cast<String>();
    final services = (manifest['services'] as List).cast<String>();
    expect(messages, hasLength(268));
    expect(services, hasLength(246));
    for (final name in messages) {
      expect(
        ros2.MessageRegistry.byRosType('aimdk_msgs/msg/$name'),
        isNotNull,
        reason: name,
      );
    }
    for (final name in services) {
      expect(
        ros2.ServiceRegistry.byServiceType('aimdk_msgs/srv/$name'),
        isNotNull,
        reason: name,
      );
    }
  });

  test(
    'custom JPEG image preserves its standard nested compressed image bytes',
    () {
      final png = File('test/fixtures/camera.png').readAsBytesSync();
      final codec = ros2.MessageRegistry.of<aimdk.JpegImage>();
      final message = codec.fromJson({
        'camera_id': 'front',
        'width': 640,
        'height': 480,
        'image': {'format': 'png', 'data': base64Encode(png)},
      });
      expect(message.cameraId, 'front');
      expect(message.image.data, png);
      final roundTrip = codec.fromJson(codec.toJson(message));
      expect(roundTrip, message);
    },
  );

  test(
    'custom message and similarly named service request remain distinct',
    () {
      final codec =
          ros2.ServiceRegistry.of<
            aimdk.PlayMediaFileServiceRequest,
            aimdk.PlayMediaFileResponse
          >();
      expect(codec.serviceType, 'aimdk_msgs/srv/PlayMediaFile');
      final request = codec.decodeRequest!({
        'media_file_req': {'file_name': '/test/media'},
      });
      expect(request.mediaFileReq, isA<aimdk.PlayMediaFileRequest>());
      expect(request.mediaFileReq.fileName, '/test/media');
      expect(request.rosType, 'aimdk_msgs/msg/PlayMediaFile_Request');
      final encoded = codec.encodeRequest(request);
      expect(codec.decodeRequest!(encoded), request);
      expect(
        ros2.MessageRegistry.byRosType('aimdk_msgs/msg/PlayMediaFileRequest'),
        isNotNull,
      );
      expect(
        ros2.MessageRegistry.byRosType('aimdk_msgs/msg/PlayMediaFile_Request'),
        isNotNull,
      );
    },
  );

  test(
    'custom service response deserializes nested headers and speed fields',
    () {
      final codec =
          ros2.ServiceRegistry.of<
            aimdk.GetRobotSpeedRequest,
            aimdk.GetRobotSpeedResponse
          >();
      final response = codec.decodeResponse({
        'speed_level': 'normal',
        'current_speed': 0.5,
      });
      expect(response.speedLevel, 'normal');
      expect(response.currentSpeed, 0.5);
      expect(codec.decodeResponse(codec.encodeResponse!(response)), response);
    },
  );
}
