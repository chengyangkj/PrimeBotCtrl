import 'dart:math';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ros_flutter_gui_app/basic/urdf_model.dart';
import 'package:ros_flutter_gui_app/basic/joint_telemetry.dart';
import 'package:ros_flutter_gui_app/page/urdf_viewer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('standing, crouching and lying poses stay on the same ground', () {
    final model = UrdfModel.parse(
      '''
      <robot name="ground-test">
        <link name="body"><visual><origin xyz="0 0 -0.2"/>
          <geometry><mesh filename="contact.stl"/></geometry></visual></link>
        <link name="foot"><visual><origin xyz="0 0 -1"/>
          <geometry><mesh filename="contact.stl" scale="2 2 1"/></geometry></visual></link>
        <joint name="leg" type="prismatic"><parent link="body"/>
          <child link="foot"/><axis xyz="0 0 1"/></joint>
      </robot>''',
      meshes: {
        'contact.stl': UrdfMesh(
          Float32List.fromList([
            -0.1,
            -0.1,
            0,
            0.1,
            -0.1,
            0,
            0,
            0.1,
            0,
            0,
            0,
            1,
          ]),
        ),
      },
    );
    final scene = UrdfThreeScene(model);
    addTearDown(scene.dispose);
    for (final pose in [0.0, 0.5, 1.2]) {
      final positions = {'leg': pose};
      final bounds = model.bounds(transforms: model.linkTransforms(positions));
      scene.updatePose(positions);
      expect(bounds.min.z + scene.groundOffset, closeTo(0, 1e-8));
      expect(scene.groundOffset, closeTo(pose == 1.2 ? 0.2 : 1 - pose, 1e-8));
      // The body lowers as the feet retract, then becomes the contact surface.
      expect(
        -0.2 + scene.groundOffset,
        closeTo(pose == 1.2 ? 0 : 0.8 - pose, 1e-8),
      );
      expect(bounds.min.x, closeTo(-0.2, 1e-6));
    }
  });
  test('URDF origin RPY and joint axes compose in the correct local frame', () {
    final model = UrdfModel.parse(
      '''<robot name="test"><link name="root"/><link name="arm"/><link name="tip"/>
  <joint name="shoulder_joint" type="revolute"><parent link="root"/><child link="arm"/><origin xyz="1 0 0" rpy="0 0 1.5707963267948966"/><axis xyz="0 0 1"/></joint>
  <joint name="tip_joint" type="fixed"><parent link="arm"/><child link="tip"/><origin xyz="1 0 0"/></joint></robot>''',
    );
    final rest = model.linkTransforms({})['tip']!.getTranslation();
    expect(rest.x, closeTo(1, 1e-6));
    expect(rest.y, closeTo(1, 1e-6));
    final moved =
        model.linkTransforms({
          'SHOULDER_JOINT': pi / 2,
        })['tip']!.getTranslation();
    expect(moved.x, closeTo(0, 1e-6));
    expect(moved.y, closeTo(0, 1e-6));
  });
  test('prismatic and mimic joint positions are driven by measured angles', () {
    final model = UrdfModel.parse(
      '''<robot name="test"><link name="a"/><link name="b"/><link name="c"/>
  <joint name="slide" type="prismatic"><parent link="a"/><child link="b"/><axis xyz="0 0 1"/></joint>
  <joint name="follower" type="prismatic"><parent link="b"/><child link="c"/><axis xyz="1 0 0"/><mimic joint="slide" multiplier="2" offset="0.1"/></joint></robot>''',
    );
    final p = model.linkTransforms({'slide': 0.2})['c']!.getTranslation();
    expect(p.z, closeTo(0.2, 1e-8));
    expect(p.x, closeTo(0.5, 1e-8));
  });
  test('complete Q1 and T1 meshes load with valid graph and bounds', () async {
    for (final kind in ['q1', 't1']) {
      final model = await UrdfModel.load(kind);
      final bounds = model.bounds();
      expect(model.meshes.length, greaterThan(10));
      expect(bounds.radius, inExclusiveRange(0.1, 2));
      expect(model.movableJoints.length, kind == 'q1' ? 22 : 14);
      expect(
        model.visuals.values
            .expand((v) => v)
            .every((v) => model.meshes.containsKey(v.mesh)),
        true,
      );
      expect(
        model.meshes.values.fold<int>(0, (sum, m) => sum + m.triangles),
        greaterThan(100000),
      );
      final source =
          jsonDecode(
                await rootBundle.loadString(
                  'assets/robots/$kind/model_source.json',
                ),
              )
              as Map<String, dynamic>;
      expect(source['source'], 'qyro-$kind-urdf-main');
      expect(source['quality'], 'high');
      for (final entry in (source['meshes'] as Map).entries) {
        expect(
          model.meshes[entry.key]!.triangles,
          entry.value['rendered_triangles'],
        );
      }
    }
  });
  testWidgets(
    'HAL owns the whole pose until its feedback expires',
    (tester) async {
      var now = DateTime(2026);
      final joints = JointTelemetry(now: () => now);
      joints.receive({
        'joints': [
          {'name': 'FL_HIP_ROLL_Joint', 'position': 0.25},
          {'name': 'bad', 'position': double.nan},
        ],
      }, fromHal: true);
      now = now.add(const Duration(milliseconds: 500));
      joints.receive({
        'name': ['fl_hip_roll_joint', 'left_elbow_joint'],
        'position': [1.0, 1.5],
      });
      await tester.pump(const Duration(milliseconds: 33));
      expect(joints.positions['flhiproll'], 0.25);
      expect(joints.positions.containsKey('leftelbow'), false);
      expect(joints.positions.containsKey('bad'), false);
      now = now.add(const Duration(milliseconds: 1500));
      expect(joints.positions['flhiproll'], 1.0);
      expect(joints.positions['leftelbow'], 1.5);
      now = now.add(const Duration(milliseconds: 500));
      expect(joints.liveNames, isEmpty);
      expect(joints.positions['flhiproll'], 1.0);
      joints.receive({
        'name': ['fl_hip_roll_joint'],
        'position': [0.5],
      });
      expect(joints.positions['flhiproll'], 0.5);
      joints.clear();
      expect(joints.positions, isEmpty);
      joints.dispose();
    },
  );
}
