import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:ros_flutter_gui_app/basic/body_posture.dart';

void main() {
  test('app yaw origin survives disconnection and new readings', () {
    final telemetry = BodyPostureTelemetry();
    addTearDown(telemetry.dispose);
    telemetry.receive({
      'posture': {'roll': 0, 'pitch': 0, 'yaw': 1.2},
    });
    telemetry.clear();
    telemetry.receive({
      'posture': {'roll': 0, 'pitch': 0, 'yaw': 2.2},
    });
    expect(telemetry.value!.yawOrigin, 1.2);
  });
  test(
    'yaw-only changes notify listeners and invalid yaw preserves tilt feedback',
    () {
      final telemetry = BodyPostureTelemetry();
      addTearDown(telemetry.dispose);
      var changes = 0;
      telemetry.addListener(() => changes++);
      for (final yaw in [3.12, -3.12]) {
        telemetry.receive({
          'posture': {'roll': 0.24, 'pitch': -1.4081, 'yaw': yaw},
        });
        expect(telemetry.value!.yaw, yaw);
      }
      expect(changes, 2);
      telemetry.receive({
        'posture': {'roll': 0.24, 'pitch': -1.4081, 'yaw': double.nan},
      });
      expect(telemetry.value!.yaw, isNull);
      expect(telemetry.value!.pitch, -1.4081);
    },
  );
  Map<String, dynamic> sample(double degrees) => {
    'posture': {'roll': 0.0, 'pitch': degrees * pi / 180},
    'is_fallen': false,
  };

  test('both pitch signs confirm only after continuous feedback', () {
    for (final angle in [80.7, -80.7]) {
      final telemetry = BodyPostureTelemetry();
      for (var ms = 0; ms <= 400; ms += 100) {
        telemetry.receive(sample(angle), at: Duration(milliseconds: ms));
        expect(telemetry.value!.lying, false);
      }
      telemetry.receive(sample(angle), at: const Duration(milliseconds: 500));
      expect(telemetry.value!.lying, true);
      telemetry.dispose();
    }
  });

  test(
    'threshold interruptions and packet gaps cannot accumulate hold time',
    () {
      final telemetry = BodyPostureTelemetry();
      addTearDown(telemetry.dispose);
      for (var ms = 0; ms <= 400; ms += 100) {
        telemetry.receive(sample(80), at: Duration(milliseconds: ms));
      }
      telemetry.receive(sample(60), at: const Duration(milliseconds: 500));
      telemetry.receive(sample(80), at: const Duration(milliseconds: 600));
      expect(telemetry.value!.lying, false);
      telemetry.receive(sample(80), at: const Duration(milliseconds: 1200));
      expect(telemetry.value!.lying, false);
      for (var ms = 1300; ms <= 1700; ms += 100) {
        telemetry.receive(sample(80), at: Duration(milliseconds: ms));
      }
      expect(telemetry.value!.lying, true);
    },
  );

  test('exit uses a lower threshold and its own sustained hold', () {
    final telemetry = BodyPostureTelemetry();
    addTearDown(telemetry.dispose);
    for (var ms = 0; ms <= 500; ms += 100) {
      telemetry.receive(sample(80), at: Duration(milliseconds: ms));
    }
    for (var ms = 600; ms <= 1300; ms += 100) {
      telemetry.receive(sample(50), at: Duration(milliseconds: ms));
    }
    expect(telemetry.value!.lying, true);
    for (var ms = 1400; ms <= 1800; ms += 100) {
      telemetry.receive(sample(10), at: Duration(milliseconds: ms));
      expect(telemetry.value!.lying, true);
    }
    telemetry.receive(sample(10), at: const Duration(milliseconds: 1900));
    expect(telemetry.value!.lying, false);
  });

  testWidgets('missing or invalid feedback expires instead of confirming', (
    tester,
  ) async {
    final telemetry = BodyPostureTelemetry();
    telemetry.receive(sample(80));
    await tester.pump(const Duration(milliseconds: 700));
    expect(telemetry.value!.lying, false);
    telemetry.receive(sample(double.nan));
    await tester.pump(const Duration(milliseconds: 1400));
    expect(telemetry.value, isNull);
    telemetry.receive({
      'posture': {'pitch': 1.4},
    });
    expect(telemetry.value, isNull);
    telemetry.dispose();
  });
}
