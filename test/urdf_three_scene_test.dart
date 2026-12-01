import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ros_flutter_gui_app/basic/urdf_model.dart';
import 'package:ros_flutter_gui_app/basic/body_posture.dart';
import 'package:ros_flutter_gui_app/basic/surface_motion.dart';
import 'package:ros_flutter_gui_app/display/robot_water.dart';
import 'package:ros_flutter_gui_app/display/urdf_three_scene.dart';
import 'package:vector_math/vector_math_64.dart' as vm;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('resting ripples keep their centers despite velocity noise and yaw', () {
    final scene = UrdfThreeScene(
      UrdfModel.parse('<robot name="test"><link name="root"/></robot>'),
    );
    addTearDown(scene.dispose);
    scene.water.contacts = [const WaterContact(0.2, -0.3, 0.1, 0.05)];
    scene.updateVelocity(const SurfaceVelocity(0.02, -0.01));
    for (var i = 0; i < 50; i++) {
      scene.bodyYaw = i * 0.1;
      scene.animate(0.1);
    }
    expect(scene.water.travel.x, 0);
    expect(scene.water.travel.y, 0);
    for (var i = 0; i < scene.water.life.length; i++) {
      if (scene.water.life[i].y == 0) continue;
      expect(scene.water.ripples[i].x, closeTo(0.2, 1e-6));
      expect(scene.water.ripples[i].y, closeTo(-0.3, 1e-6));
    }
    scene.updateVelocity(const SurfaceVelocity(0, 0));
    scene.animate(0.1);
    expect(scene.water.travel.x, 0);
    expect(scene.water.travel.y, 0);
  });
  test(
    'surface moves backwards relative to walking without moving the robot or camera',
    () {
      final scene = UrdfThreeScene(
        UrdfModel.parse('<robot name="test"><link name="root"/></robot>'),
      );
      addTearDown(scene.dispose);
      scene.water.contacts = [const WaterContact(0, 0, 0.1, 0.05)];
      final robot = scene.robot.matrix.storage.toList();
      final camera = scene.camera.position.storage.toList();
      scene.updateVelocity(const SurfaceVelocity(1, 0));
      for (var i = 0; i < 3; i++) {
        scene.animate(0.1);
      }
      expect(scene.water.travel.x, closeTo(0.3, 1e-6));
      expect(scene.water.ripples.first.x - scene.water.travel.x, lessThan(0));
      scene.updateVelocity(const SurfaceVelocity(-1, 0));
      scene.animate(0.1);
      expect(scene.water.travel.x, closeTo(0.2, 1e-6));
      scene.bodyYaw = pi / 2;
      scene.updateVelocity(const SurfaceVelocity(1, 0));
      scene.animate(0.1);
      expect(scene.water.travel.y, closeTo(0.1, 1e-6));
      scene.updateVelocity(const SurfaceVelocity(0, 0));
      scene.animate(0.1);
      expect(scene.water.travel.y, closeTo(0.1, 1e-6));
      expect(scene.robot.matrix.storage.toList(), robot);
      expect(scene.camera.position.storage.toList(), camera);
    },
  );
  test(
    'contact-sized ripples grow when folded legs bring the body onto water',
    () {
      final model = UrdfModel.parse(
        '''<robot name="contact"><link name="body"><visual>
      <origin xyz="0 0 -0.2"/><geometry><mesh filename="body"/></geometry></visual></link>
      <link name="foot"><visual><origin xyz="0 0 -1"/><geometry><mesh filename="foot"/></geometry></visual></link>
      <joint name="leg" type="prismatic"><parent link="body"/><child link="foot"/><axis xyz="0 0 1"/></joint></robot>''',
        meshes: {
          for (final size in {'body': 0.5, 'foot': 0.1}.entries)
            size.key: UrdfMesh(
              Float32List.fromList([
                -size.value,
                -size.value,
                0,
                size.value,
                -size.value,
                0,
                0,
                size.value,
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
      final foot = scene.water.contacts.single;
      scene.updatePose({'leg': 1.2});
      final body = scene.water.contacts.single;
      expect(body.rx * body.ry, greaterThan(foot.rx * foot.ry * 10));
      expect(scene.floor.position.z, 0);
    },
  );
  test(
    'recreated digital twin retains app origin and water stays fixed',
    () async {
      final model = await UrdfModel.load('q1');
      final telemetry = BodyPostureTelemetry();
      telemetry.receive({
        'posture': {'roll': 0, 'pitch': 0, 'yaw': 1.2},
      });
      telemetry.clear();
      telemetry.receive({
        'posture': {'roll': 0, 'pitch': 0, 'yaw': 2.2},
      });
      final scene = UrdfThreeScene(model);
      addTearDown(scene.dispose);
      addTearDown(telemetry.dispose);
      scene.updateBodyPosture(telemetry.value);
      expect(scene.bodyYaw, closeTo(1, 1e-6));
      final platform = scene.floor.matrix.storage.toList();
      for (final pitch in [0.0, -1.4081]) {
        scene.updateBodyPosture(
          BodyPosture(
            roll: 0.24,
            pitch: pitch,
            yaw: 2.2,
            yawOrigin: 1.2,
            lying: pitch != 0,
          ),
        );
        expect(scene.floor.matrix.storage.toList(), platform);
        expect(scene.floor.position.z, 0);
        for (final entry in model.visuals.entries) {
          for (final visual in entry.value) {
            final matrix = vm.Matrix4.copy(scene.bodyRotation)
              ..multiply(scene.transforms[entry.key]!)
              ..multiply(visual.origin);
            final points = model.meshes[visual.mesh]!.supportPoints!;
            for (var i = 0; i < points.length; i += 3) {
              final point = matrix.transform3(
                vm.Vector3(points[i], points[i + 1], points[i + 2]),
              );
              expect(
                sqrt(point.x * point.x + point.y * point.y),
                lessThan(100.0),
              );
            }
          }
        }
      }
    },
  );
  test(
    'yaw turns robot and cloud through the short arc while camera stays manual',
    () async {
      final model = await UrdfModel.load('q1');
      final scene = UrdfThreeScene(model);
      addTearDown(scene.dispose);
      scene.yaw = 0.4;
      scene.updateCamera();
      final cameraPosition = scene.camera.position.storage.toList();
      BodyPosture heading(double degrees) => BodyPosture(
        roll: 0.24,
        pitch: -1.4081,
        lying: true,
        yaw: degrees * pi / 180,
      );
      scene.updateBodyPosture(heading(179));
      expect(scene.bodyYaw, 0);
      scene.updateBodyPosture(heading(-179));
      expect(scene.bodyYaw, closeTo(2 * pi / 180, 1e-6));
      scene.updateBodyPosture(heading(179));
      expect(scene.bodyYaw, closeTo(0, 1e-6));
      scene.updateBodyPosture(heading(-179));
      scene.updateBodyPosture(heading(-89));
      expect(scene.bodyYaw, closeTo(92 * pi / 180, 1e-6));
      final torso = vm.Matrix4.copy(scene.bodyRotation)
        ..multiply(scene.transforms['torso_link']!);
      final expected = vm.Matrix4.rotationZ(92 * pi / 180)
        ..multiply(vm.Matrix4.rotationY(-1.4081))
        ..multiply(vm.Matrix4.rotationX(0.24));
      for (final i in [0, 1, 2, 4, 5, 6, 8, 9, 10]) {
        expect(torso.storage[i], closeTo(expected.storage[i], 1e-6));
      }
      final bounds = model.bounds(
        transforms: {
          for (final e in scene.transforms.entries)
            e.key: vm.Matrix4.copy(scene.bodyRotation)..multiply(e.value),
        },
      );
      expect(bounds.min.z + scene.groundOffset, closeTo(0, 1e-6));
      expect(
        scene.robot.matrix.storage.toList(),
        scene.pointCloud.matrix.storage.toList(),
      );
      scene.updateCamera();
      expect(scene.yaw, 0.4);
      expect(scene.camera.position.storage.toList(), cameraPosition);
      final frozen = scene.robot.matrix.storage.toList();
      scene.updateBodyPosture(null);
      expect(scene.robot.matrix.storage.toList(), frozen);
      scene.updateBodyPosture(heading(40));
      expect(scene.bodyYaw, closeTo(221 * pi / 180, 1e-6));
      scene.updateBodyPosture(heading(50));
      expect(scene.bodyYaw, closeTo(231 * pi / 180, 1e-6));
      scene.updateBodyPosture(heading(40));
      expect(scene.bodyYaw, closeTo(221 * pi / 180, 1e-6));
    },
  );
  test(
    'Q1 lies with straight legs and torso feedback does not double waist rotation',
    () async {
      final model = await UrdfModel.load('q1');
      final scene = UrdfThreeScene(model);
      addTearDown(scene.dispose);
      final standingHeight = scene.groundOffset;
      scene.updatePose({'waist_roll_joint': 0.2});
      for (final pitch in [-80.7 * pi / 180, 80.7 * pi / 180]) {
        scene.updateBodyPosture(
          BodyPosture(roll: 0.24, pitch: pitch, lying: true),
        );
        final rotated = {
          for (final e in scene.transforms.entries)
            e.key: vm.Matrix4.copy(scene.bodyRotation)..multiply(e.value),
        };
        final bounds = model.bounds(transforms: rotated);
        expect(bounds.min.z + scene.groundOffset, closeTo(0, 1e-6));
        expect(bounds.max.z + scene.groundOffset, lessThan(standingHeight));
        final expected = vm.Matrix4.rotationY(pitch)
          ..multiply(vm.Matrix4.rotationX(0.24));
        final torso = rotated['torso_link']!;
        for (final i in [0, 1, 2, 4, 5, 6, 8, 9, 10]) {
          expect(torso.storage[i], closeTo(expected.storage[i], 1e-6));
        }
        expect(
          scene.robot.matrix.storage.toList(),
          scene.pointCloud.matrix.storage.toList(),
        );
        expect(scene.positions.length, 1); // No leg folding commands/angles.
      }
      final frozen = scene.robot.matrix.storage.toList();
      scene.updateBodyPosture(null);
      expect(scene.robot.matrix.storage.toList(), frozen);
    },
  );
  test(
    'contact hull matches exhaustive high-detail geometry across poses',
    () async {
      final random = Random(7);
      for (final kind in ['q1', 't1']) {
        final model = await UrdfModel.load(kind);
        final exhaustive = UrdfModel.parse(
          await rootBundle.loadString('assets/robots/$kind/robot.urdf'),
          meshes: {
            for (final e in model.meshes.entries) e.key: UrdfMesh(e.value.data),
          },
        );
        expect(
          model.meshes.values.fold<int>(
            0,
            (n, m) => n + m.supportPoints!.length,
          ),
          lessThan(
            model.meshes.values.fold<int>(0, (n, m) => n + m.data.length) ~/ 10,
          ),
        );
        for (var i = 0; i < 6; i++) {
          final pose = {
            for (final joint in model.movableJoints)
              joint.name: (random.nextDouble() - 0.5) * 3,
          };
          final transforms = model.linkTransforms(pose);
          final fast = model.bounds(transforms: transforms);
          final full = exhaustive.bounds(transforms: transforms);
          for (var axis = 0; axis < 3; axis++) {
            expect(fast.min[axis], closeTo(full.min[axis], 1e-6));
            expect(fast.max[axis], closeTo(full.max[axis], 1e-6));
          }
        }
      }
    },
  );

  test(
    'GPU buffers remain unchanged while link transforms and cloud update',
    () async {
      final model = await UrdfModel.load('t1');
      final scene = UrdfThreeScene(model);
      addTearDown(scene.dispose);
      final link = scene.links[model.movableJoints.first.child]!;
      final geometry = link.children.first.geometry!;
      final positionAttribute = geometry.getAttributeFromString('position');
      final before = link.matrix.storage.toList();
      scene.updatePose({model.movableJoints.first.name: 0.5});
      expect(link.matrix.storage.toList(), isNot(before));
      expect(identical(geometry, link.children.first.geometry), true);
      expect(
        identical(
          positionAttribute,
          geometry.getAttributeFromString('position'),
        ),
        true,
      );
      scene.scene.updateMatrixWorld(true);
      final world = link.matrixWorld.storage;
      final expected = vm.Matrix4.translationValues(0, 0, scene.groundOffset)
        ..multiply(scene.transforms[model.movableJoints.first.child]!);
      for (var i = 0; i < 16; i++) {
        expect(world[i], closeTo(expected.storage[i], 1e-5));
      }
      scene.updateCloud([vm.Vector3(1, 2, 3)]);
      expect(scene.pointCloud.position.z, scene.robot.position.z);
      expect(scene.pointCloud.geometry!.drawRange['count'], 1);
      scene.updateCloud(const []);
      expect(scene.pointCloud.geometry!.drawRange['count'], 0);
      final oldTime = scene.floorMaterial.uniforms['uTime']['value'];
      scene.animate(0.016, reducedMotion: true);
      expect(scene.floorMaterial.uniforms['uTime']['value'], oldTime);
      scene.animate(0.016);
      expect(
        scene.floorMaterial.uniforms['uTime']['value'],
        greaterThan(oldTime),
      );
    },
  );
}
