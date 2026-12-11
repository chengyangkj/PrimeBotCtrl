import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' as vm;
import 'package:ros_flutter_gui_app/basic/body_posture.dart';
import 'package:ros_flutter_gui_app/basic/battery_telemetry.dart';
import 'package:ros_flutter_gui_app/basic/urdf_model.dart';
import 'package:ros_flutter_gui_app/page/urdf_viewer.dart';
import 'package:ros_flutter_gui_app/provider/ros_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final kind in ['q1', 't1']) {
    test(
      '$kind charging connector follows its body and cable ends at ground',
      () async {
        final scene = UrdfThreeScene(await UrdfModel.load(kind));
        addTearDown(scene.dispose);
        final effect = scene.charging;
        expect(effect.link, kind == 'q1' ? 'torso_link' : 'BASELINK');
        if (kind == 'q1') {
          expect(effect.localPort.y, closeTo(0, 0.0001));
          expect(effect.localPort.z, closeTo(0.082, 1e-6));
          // The dotted contact array is below the upper recess, above the waist.
          expect(effect.localPort.x, greaterThan(-0.090));
        }
        expect(
          effect.localDirection,
          kind == 'q1' ? vm.Vector3(-1, 0, 0) : vm.Vector3(0, -1, 0),
        );
        expect(effect.group.visible, false);
        effect.setCharging(true);
        scene.animate(0, reducedMotion: true);
        final geometry = effect.geometry;
        final positions = geometry.getAttributeFromString('position');
        for (final heading in [0.0, 0.8, 1.6]) {
          scene.updateBodyPosture(
            BodyPosture(
              roll: 0.15,
              pitch: -0.2,
              yaw: heading,
              yawOrigin: 0,
              lying: false,
            ),
          );
          final world = vm.Matrix4.translationValues(0, 0, scene.groundOffset)
            ..multiply(scene.bodyRotation)
            ..multiply(scene.transforms[effect.link]!);
          final expected = world.transform3(effect.localPort.clone());
          expect((effect.port - expected).length, lessThan(1e-6));
          expect(effect.connector.position.x, closeTo(expected.x, 1e-6));
          expect(effect.connector.position.y, closeTo(expected.y, 1e-6));
          expect(effect.connector.position.z, closeTo(expected.z, 1e-6));
          expect(effect.cableEnd.z, 0.007);
          expect(effect.geometry, same(geometry));
          expect(
            effect.geometry.getAttributeFromString('position'),
            same(positions),
          );
          for (var i = 0; i < positions.count; i++) {
            expect(positions.getX(i).isFinite, true);
            expect(positions.getY(i).isFinite, true);
            expect(positions.getZ(i), greaterThanOrEqualTo(0));
          }
        }
        final normals = geometry.getAttributeFromString('normal');
        vm.Vector3 vertex(int index) => vm.Vector3(
          positions.getX(index),
          positions.getY(index),
          positions.getZ(index),
        );
        final faceNormal = (vertex(1) - vertex(0)).cross(vertex(9) - vertex(0));
        expect(
          faceNormal.dot(
            vm.Vector3(normals.getX(0), normals.getY(0), normals.getZ(0)),
          ),
          greaterThan(0),
        );
      },
    );
  }

  test(
    'charging reveals smoothly, reuses geometry, and fades out completely',
    () {
      final scene = UrdfThreeScene(
        UrdfModel.parse('<robot name="q1"><link name="root"/></robot>'),
      );
      addTearDown(scene.dispose);
      final effect = scene.charging;
      final geometry = effect.geometry;
      effect.setCharging(true);
      scene.animate(0.016);
      expect(effect.strength, inExclusiveRange(0, 1));
      expect(effect.reveal, inExclusiveRange(0, 1));
      expect(
        (effect.connector.position.x - effect.port.x).abs(),
        greaterThan(0.01),
      );
      final time = effect.cableMaterial.uniforms['uTime']['value'] as double;
      for (var i = 0; i < 100; i++) {
        effect.setCharging(true);
        scene.animate(0.016);
      }
      expect(effect.reveal, 1.1);
      expect(
        effect.cableMaterial.uniforms['uTime']['value'],
        greaterThan(time),
      );
      expect(effect.connector.position.x, closeTo(effect.port.x, 1e-6));
      expect(effect.geometry, same(geometry));
      effect.setCharging(false);
      scene.animate(0.016);
      expect(effect.group.visible, true);
      for (var i = 0; i < 100; i++) {
        scene.animate(0.016);
      }
      expect(effect.group.visible, false);
      expect(effect.strength, 0);
    },
  );

  test('reduced motion shows static charging and disposes its geometry', () {
    final scene = UrdfThreeScene(
      UrdfModel.parse('<robot name="q1"><link name="root"/></robot>'),
    );
    final effect = scene.charging;
    var released = false;
    effect.geometry.addEventListener('dispose', (_) => released = true);
    effect.setCharging(true);
    scene.animate(0.016, reducedMotion: true);
    expect(effect.strength, 1);
    expect(effect.reveal, 1.1);
    expect(effect.cableMaterial.uniforms['uTime']['value'], 0.0);
    effect.setCharging(false);
    scene.animate(0.016, reducedMotion: true);
    expect(effect.group.visible, false);
    scene.dispose();
    expect(released, true);
    effect.setCharging(true);
    expect(effect.group.visible, false);
  });

  test(
    'body fill uses live height when lying, shares mesh buffers and retains colors',
    () async {
      final scene = UrdfThreeScene(await UrdfModel.load('q1'));
      addTearDown(scene.dispose);
      final original = scene.links['torso_link']!.children.first;
      final originalMaterial = original.material;
      scene.updateBattery(
        const BatteryTelemetry(
          isBms: true,
          percentage: 50,
          chargeState: BatteryChargeState.charging,
        ),
      );
      scene.animate(0, reducedMotion: true);
      final glow = scene.chargingGlow;
      expect(glow.level, 0.5);
      final overlay = scene.links['torso_link']!.children.singleWhere(
        (mesh) => mesh.name == 'charging-body-glow',
      );
      expect(overlay.geometry, same(original.geometry));
      expect(original.material, same(originalMaterial));
      final uprightHeight =
          glow.material.uniforms['uMaxHeight']['value'] as double;
      scene.updateBodyPosture(
        const BodyPosture(roll: 0.24, pitch: -1.4081, lying: true),
      );
      final lyingHeight =
          glow.material.uniforms['uMaxHeight']['value'] as double;
      expect(lyingHeight, lessThan(uprightHeight));
      expect(glow.material.uniforms['uMinHeight']['value'], 0.0);
      expect(glow.level, 0.5);
      expect(glow.material.uniforms['uLevel']['value'], 0.5);
      scene.updateBattery(
        const BatteryTelemetry(
          isBms: true,
          chargeState: BatteryChargeState.full,
        ),
      );
      scene.animate(0, reducedMotion: true);
      expect(glow.level, 1.0);
      expect(glow.active, true);
      expect(original.material, same(originalMaterial));
      scene.updateBattery(null);
      scene.animate(0, reducedMotion: true);
      expect(glow.meshes.every((mesh) => !mesh.visible), true);
    },
  );

  test(
    'arriving cable flow synchronizes the body flash and completed BMS stays full',
    () {
      final scene = UrdfThreeScene(
        UrdfModel.parse('<robot name="q1"><link name="root"/></robot>'),
      );
      addTearDown(scene.dispose);
      scene.updateBattery(
        const BatteryTelemetry(
          isBms: true,
          percentage: 70,
          chargeState: BatteryChargeState.charging,
        ),
      );
      scene.animate(0.1);
      scene.animate(0.1);
      final quiet =
          scene.chargingGlow.material.uniforms['uArrival']['value'] as double;
      for (var i = 0; i < 5; i++) {
        scene.animate(0.1);
      }
      final material = scene.chargingGlow.material;
      expect(
        material.uniforms['uTime']['value'],
        scene.charging.cableMaterial.uniforms['uTime']['value'],
      );
      expect(
        material.uniforms['uArrival']['value'],
        scene.charging.arrivalPulse,
      );
      expect(material.uniforms['uArrival']['value'], greaterThan(quiet + 0.9));
      scene.updateBattery(
        const BatteryTelemetry(
          isBms: true,
          percentage: 100,
          chargeState: BatteryChargeState.idle,
        ),
      );
      scene.animate(0, reducedMotion: true);
      expect(scene.chargingGlow.active, true);
      expect(scene.chargingGlow.level, 1.0);
      expect(scene.chargingGlow.material.uniforms['uArrival']['value'], 0.0);
      scene.updateBattery(
        const BatteryTelemetry(
          isBms: true,
          percentage: 100,
          chargeState: BatteryChargeState.discharging,
        ),
      );
      expect(scene.chargingGlow.active, false);
    },
  );

  testWidgets(
    'live battery charging enables effect; full, discharge and expiry clear it',
    (tester) async {
      final channel = RosChannel(autoConnect: false);
      late UrdfThreeScene scene;
      await tester.pumpWidget(
        MaterialApp(
          home: UrdfViewer(
            model: UrdfModel.parse(
              '<robot name="q1"><link name="root"/></robot>',
            ),
            joints: channel.joints,
            battery: channel.battery,
            showAppearanceToggle: false,
            surfaceBuilder: (_, value) {
              scene = value;
              return const SizedBox.expand();
            },
          ),
        ),
      );
      expect(scene.charging.active, false);
      for (final state in BatteryChargeState.values) {
        channel.battery.value = BatteryTelemetry(
          isBms: true,
          chargeState: state,
        );
        expect(scene.charging.active, state == BatteryChargeState.charging);
      }
      await channel.bmsCallback({
        'current': 1800,
        'remaining_capacity_percentage': 60,
      });
      expect(scene.charging.active, true);
      expect(scene.chargingGlow.active, true);
      await tester.pump(RosChannel.batteryTimeout);
      expect(scene.charging.active, false);
      expect(scene.chargingGlow.active, false);
      await tester.pumpWidget(const SizedBox());
      channel.dispose();
      expect(tester.takeException(), isNull);
    },
  );
}
