import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' as vm;
import 'package:ros_flutter_gui_app/basic/obstacle_cloud.dart';

Map<String, dynamic> cloudMessage({Endian endian = Endian.little}) {
  final bytes = ByteData(32);
  for (var i = 0; i < 2; i++) {
    bytes.setFloat32(i * 16, 1 + i.toDouble(), endian);
    bytes.setFloat32(i * 16 + 4, -2, endian);
    bytes.setFloat32(i * 16 + 8, i == 0 ? 0.5 : double.nan, endian);
  }
  return {
    'header': {'frame_id': 'sensor'},
    'width': 1,
    'height': 2,
    'point_step': 12,
    'row_step': 16,
    'is_bigendian': endian == Endian.big,
    'fields': [
      for (var i = 0; i < 3; i++)
        {
          'name': ['x', 'y', 'z'][i],
          'offset': i * 4,
          'datatype': 7,
        },
    ],
    'data': base64Encode(bytes.buffer.asUint8List()),
  };
}

void main() {
  test(
    'PointCloud2 decodes row padding, endianness and ignores nonfinite points',
    () {
      for (final endian in [Endian.little, Endian.big]) {
        final points = decodePointCloud(cloudMessage(endian: endian));
        expect(points.length, 1);
        expect(points.single, vm.Vector3(1, -2, 0.5));
      }
      final bad = cloudMessage()..['data'] = 'AA==';
      expect(() => decodePointCloud(bad), throwsFormatException);
    },
  );

  testWidgets('only resolved frames render and stale point clouds expire', (
    tester,
  ) async {
    final cloud = ObstacleCloud();
    cloud.receive(cloudMessage());
    expect(cloud.inRobotFrame('pelvis', {}), isEmpty);
    cloud.receiveTransforms({
      'transforms': [
        {
          'header': {'frame_id': 'pelvis'},
          'child_frame_id': 'sensor',
          'transform': {
            'translation': {'x': 2, 'y': 0, 'z': 0},
            'rotation': {'x': 0, 'y': 0, 'z': 0, 'w': 1},
          },
        },
      ],
    }, isStatic: true);
    expect(cloud.inRobotFrame('pelvis', {}).single, vm.Vector3(3, -2, 0.5));
    expect(cloud.inRobotFrame('sensor', {}).single, vm.Vector3(1, -2, 0.5));
    await tester.pump(ObstacleCloud.timeout);
    expect(cloud.points, isEmpty);
    cloud.dispose();
  });
}
