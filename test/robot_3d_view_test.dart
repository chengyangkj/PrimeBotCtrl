import 'dart:typed_data';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';
import 'package:ros_flutter_gui_app/basic/urdf_model.dart';
import 'package:ros_flutter_gui_app/basic/joint_telemetry.dart';
import 'package:ros_flutter_gui_app/basic/body_posture.dart';
import 'package:ros_flutter_gui_app/basic/robot_identity.dart';
import 'package:ros_flutter_gui_app/basic/mc_action.dart';
import 'package:ros_flutter_gui_app/generated/robot_interfaces/aimdk_msgs.dart'
    as aimdk;
import 'package:ros_flutter_gui_app/global/setting.dart';
import 'package:ros_flutter_gui_app/l10n/app_localizations.dart';
import 'package:ros_flutter_gui_app/page/robot_main_page.dart';
import 'package:ros_flutter_gui_app/page/urdf_viewer.dart';
import 'package:ros_flutter_gui_app/page/mc_action_menu.dart';
import 'package:ros_flutter_gui_app/page/robot_color_editor.dart';
import 'package:ros_flutter_gui_app/page/robot_view_mode_button.dart';
import 'package:ros_flutter_gui_app/service/app_remote_controller.dart';
import 'package:ros_flutter_gui_app/provider/robot_color_provider.dart';
import 'package:ros_flutter_gui_app/provider/ros_channel.dart';

class _ViewChannel extends RosChannel {
  _ViewChannel(this.series) : super(autoConnect: false);
  final String series;
  @override
  Future<RobotIdentity> getRobotIdentity() async {
    final value = RobotIdentity.detect(series: series);
    robotIdentity.value = value;
    return value;
  }

  @override
  Future<List<RobotMove>> listMcActions() async =>
      series == 'Q1' ? RobotMove.qSeries : RobotMove.quadruped;
  @override
  Future<aimdk.McActionInfo> getMcAction() async => aimdk.McActionInfo();
}

void main() {
  testWidgets('view mode preference restores both modes when reopening', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'test',
      packageName: 'test',
      version: 'test',
      buildNumber: '1',
      buildSignature: '',
    );
    await globalSetting.init();
    final channel = _ViewChannel('unknown');
    Widget page() => Provider<RosChannel>.value(
      value: channel,
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const RobotMainPage(),
      ),
    );
    bool fixed() => tester
        .widget<RobotViewModeButton>(find.byType(RobotViewModeButton))
        .fixed;
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(fixed(), true);
    for (final mode in [false, true]) {
      await tester.tap(find.byKey(const ValueKey('robot-view-mode-toggle')));
      await tester.pumpAndSettle();
      expect(fixed(), mode);
      expect(globalSetting.prefs.getBool('robotFixedView'), mode);
      await tester.pumpWidget(const SizedBox());
      final restored = Setting();
      await restored.init();
      expect(restored.robotFixedView, mode);
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      expect(fixed(), mode);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    channel.dispose();
  });

  testWidgets(
    'fixed mode permits manual viewing and smoothly returns on remote start',
    (tester) async {
      final joints = JointTelemetry();
      final remote = AppRemoteController(
        isConnected: () => true,
        publish: (_) {},
      );
      final model = UrdfModel.parse(
        '<robot name="test"><link name="root"/></robot>',
      );
      late UrdfThreeScene scene;
      Widget view(bool fixed) => MaterialApp(
        home: Scaffold(
          body: UrdfViewer(
            model: model,
            joints: joints,
            remote: remote,
            fixedView: fixed,
            showAppearanceToggle: false,
            surfaceBuilder: (_, value) {
              scene = value;
              return const SizedBox.expand();
            },
          ),
        ),
      );
      await tester.pumpWidget(view(true));
      expect(scene.fixedView, true);
      final initialYaw = scene.yaw;
      final drag = await tester.startGesture(const Offset(300, 250));
      await drag.moveBy(const Offset(100, 20));
      await drag.up();
      expect(scene.yaw, isNot(initialYaw));
      final manualYaw = scene.yaw;
      remote.setInput(const RemoteInput(angular: 1));
      expect(scene.yaw, manualYaw);
      scene.animate(0.016);
      expect(
        (scene.yaw - initialYaw).abs(),
        lessThan((manualYaw - initialYaw).abs()),
      );
      for (var i = 0; i < 100; i++) {
        scene.animate(0.016);
      }
      expect(scene.yaw, closeTo(initialYaw, 0.0001));
      remote.stop(requireRelease: false);
      await tester.pumpWidget(view(false));
      scene.yaw = 0.7;
      remote.setInput(const RemoteInput(forward: 1));
      for (var i = 0; i < 20; i++) {
        scene.animate(0.016);
      }
      expect(scene.yaw, 0.7);
      await tester.pumpWidget(const SizedBox());
      remote.dispose();
      joints.dispose();
    },
  );

  testWidgets(
    'confirmed pitch tilts the whole Q1 with straight legs without a status overlay',
    (tester) async {
      final model = await tester.runAsync(() => UrdfModel.load('q1'));
      final joints = JointTelemetry();
      final body = BodyPostureTelemetry();
      late UrdfThreeScene scene;
      await tester.pumpWidget(
        MaterialApp(
          home: UrdfViewer(
            model: model!,
            joints: joints,
            bodyPosture: body,
            surfaceBuilder: (_, value) {
              scene = value;
              return const SizedBox.expand();
            },
          ),
        ),
      );
      for (var ms = 0; ms <= 500; ms += 100) {
        body.receive({
          'posture': {'roll': 0.24, 'pitch': -1.4081},
        }, at: Duration(milliseconds: ms));
      }
      await tester.pump();
      expect(find.textContaining('躺地'), findsNothing);
      expect(scene.positions, isEmpty);
      expect(scene.bodyRotation.storage[2].abs(), greaterThan(0.9));
      final cameraYaw = scene.yaw;
      final initialRotation = scene.bodyRotation.storage.toList();
      for (final yaw in [0.0, 1.0]) {
        body.receive({
          'posture': {'roll': 0.24, 'pitch': -1.4081, 'yaw': yaw},
        });
      }
      expect(scene.bodyYaw, closeTo(1.0, 1e-6));
      expect(scene.bodyRotation.storage.toList(), isNot(initialRotation));
      expect(scene.yaw, cameraYaw);
      final pose = scene.robot.matrix.storage.toList();
      await tester.pump(const Duration(seconds: 3));
      expect(find.textContaining('姿态 —'), findsNothing);
      expect(scene.robot.matrix.storage.toList(), pose);
      await tester.pumpWidget(const SizedBox());
      joints.dispose();
      body.dispose();
    },
  );
  testWidgets('orbit and pinch survive an inner scale recognizer', (
    tester,
  ) async {
    final model = UrdfModel.parse(
      '<robot name="test"><link name="root"/></robot>',
    );
    final joints = JointTelemetry();
    addTearDown(joints.dispose);
    late UrdfThreeScene scene;
    await tester.pumpWidget(
      MaterialApp(
        home: UrdfViewer(
          model: model,
          joints: joints,
          surfaceBuilder: (_, value) {
            scene = value;
            return GestureDetector(
              onScaleUpdate: (_) {},
              child: const SizedBox.expand(),
            );
          },
        ),
      ),
    );
    final yaw = scene.yaw;
    final drag = await tester.startGesture(const Offset(250, 250));
    await drag.moveBy(const Offset(60, 25));
    expect(scene.yaw, lessThan(yaw));
    await drag.cancel();
    final a = await tester.startGesture(const Offset(200, 250), pointer: 2);
    final b = await tester.startGesture(const Offset(300, 250), pointer: 3);
    final pinchYaw = scene.yaw;
    final pinchZoom = scene.zoom;
    await b.moveBy(const Offset(100, 0));
    expect(scene.zoom, closeTo(pinchZoom * 2, 1e-6));
    expect(scene.yaw, pinchYaw);
    await b.up();
    await a.up();
    final mouse = await tester.startGesture(
      const Offset(250, 250),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(-30, 0));
    expect(scene.yaw, greaterThan(pinchYaw));
    await mouse.up();
    final zoom = scene.zoom;
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(250, 250),
        scrollDelta: Offset(0, 100),
      ),
    );
    expect(scene.zoom, lessThan(zoom));
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('T1 lowers onto a fixed floor when its legs fold', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 460);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final model = await tester.runAsync(() => UrdfModel.load('t1'));
    final joints = JointTelemetry();
    addTearDown(joints.dispose);
    late UrdfThreeScene scene;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: UrdfViewer(
            model: model!,
            joints: joints,
            surfaceBuilder: (_, value) {
              scene = value;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    final standingHeight = scene.groundOffset;
    final standingCenter = scene.center.clone();
    for (final pose in ['standing', 'lying']) {
      if (pose == 'lying') {
        joints.receive({
          'name': [
            for (final leg in ['FL', 'FR', 'RL', 'RR']) ...[
              '${leg}_HIP_PITCH_Joint',
              '${leg}_KNEE_Joint',
            ],
          ],
          'position': [
            for (var leg = 0; leg < 4; leg++) ...[-1.4, 2.8],
          ],
        });
        await tester.pump(const Duration(milliseconds: 110));
        expect(scene.groundOffset, lessThan(standingHeight * 0.6));
        expect(scene.center, standingCenter);
      }
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Q1 and T1 render in the main screen and measured joints change their pose',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      PackageInfo.setMockInitialValues(
        appName: 'test',
        packageName: 'test',
        version: 'test',
        buildNumber: '1',
        buildSignature: '',
      );
      await globalSetting.init();
      for (final series in ['Q1', 'T1']) {
        // Legacy manual preferences must not override the connected robot.
        await globalSetting.prefs.setString(
          'robotModel',
          series == 'Q1' ? 't1' : 'q1',
        );
        final colors = RobotColorProvider();
        await colors.ready;
        tester.view.physicalSize = const Size(900, 460);
        tester.view.devicePixelRatio = 1;
        final model = await tester.runAsync(
          () => UrdfModel.load(series.toLowerCase()),
        );
        final channel = _ViewChannel(series);
        late UrdfThreeScene gpuScene;
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              Provider<RosChannel>.value(value: channel),
              ChangeNotifierProvider<RobotColorProvider>.value(value: colors),
            ],
            child: MaterialApp(
              theme: ThemeData.dark(),
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: RobotMainPage(
                robotSurfaceBuilder: (_, value) {
                  gpuScene = value;
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        );
        for (
          var i = 0;
          i < 25 && find.byType(UrdfViewer).evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(find.byType(UrdfViewer), findsOneWidget);
        expect(tester.takeException(), isNull);
        expect(find.byIcon(Icons.zoom_in), findsNothing);
        expect(find.byIcon(Icons.zoom_out), findsNothing);
        channel.mcState.value = aimdk.McCommonState(
          actionInfo: aimdk.McActionInfo(
            currentAction: aimdk.McAction(value: series == 'Q1' ? 1002 : 102),
            actionDesc: series == 'Q1'
                ? 'BIPED_WALK_RUN'
                : 'QUADRUPED_LOCOMOTION_DEFAULT',
          ),
        );
        await tester.pump();
        expect(find.byKey(const ValueKey('current-mc-action')), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('current-mc-action')))
              .data,
          series == 'Q1' ? '走跑' : '四足行走/奔跑模式',
        );
        expect(
          tester
              .widgetList<GameSkillButton>(find.byType(GameSkillButton))
              .where((b) => b.selected)
              .length,
          1,
        );
        channel.mcState.value = null;
        await tester.pump();
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('current-mc-action')))
              .data,
          '动作 —',
        );
        expect(
          tester
              .widgetList<GameSkillButton>(find.byType(GameSkillButton))
              .any((b) => b.selected),
          false,
        );

        final joint = model!.movableJoints.first;
        channel.joints.receive({
          'joints': [
            {'name': joint.name, 'position': 0.55},
          ],
        });
        final cloudBytes = ByteData(36);
        for (var i = 0; i < 3; i++) {
          cloudBytes.setFloat32(i * 12, 0.8 + i * 0.15, Endian.little);
          cloudBytes.setFloat32(i * 12 + 4, -0.8, Endian.little);
          cloudBytes.setFloat32(i * 12 + 8, 0.4, Endian.little);
        }
        channel.obstacles.receive({
          'header': {'frame_id': model.root},
          'width': 3,
          'height': 1,
          'point_step': 12,
          'row_step': 36,
          'fields': [
            for (var i = 0; i < 3; i++)
              {
                'name': ['x', 'y', 'z'][i],
                'offset': i * 4,
                'datatype': 7,
              },
          ],
          'data': cloudBytes.buffer.asUint8List().toList(),
        });
        await tester.pump(const Duration(milliseconds: 110));
        expect(gpuScene.positions[canonicalJointName(joint.name)], 0.55);
        expect(gpuScene.cloud.length, 3);
        expect(gpuScene.pointCloud.position.z, gpuScene.robot.position.z);
        expect(gpuScene.fixedView, true);
        expect(
          find.byKey(const ValueKey('obstacle-cloud-toggle')),
          findsNothing,
        );
        await tester.tap(find.byKey(const ValueKey('robot-view-mode-toggle')));
        await tester.pump();
        expect(gpuScene.fixedView, false);
        expect(globalSetting.robotFixedView, false);
        final previousYaw = gpuScene.yaw;
        final swipe = await tester.startGesture(const Offset(400, 160));
        await swipe.moveBy(const Offset(60, 0));
        await swipe.up();
        await tester.pump();
        expect(gpuScene.yaw, isNot(previousYaw));
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const ValueKey('robot-view-mode-toggle')));
        await tester.pump();
        expect(find.byKey(const ValueKey('robot-model-menu')), findsNothing);
        expect(find.byIcon(Icons.smart_toy_outlined), findsNothing);
        final editingKind = series.toLowerCase();
        await tester.tap(
          find.byKey(const ValueKey('robot-color-editor-toggle')),
        );
        for (
          var i = 0;
          i < 50 && find.byType(RobotColorEditor).evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(find.byType(RobotColorEditor), findsOneWidget);
        final editor = tester.widget<RobotColorEditor>(
          find.byType(RobotColorEditor),
        );
        final viewer = tester.widget<UrdfViewer>(find.byType(UrdfViewer));
        expect(viewer.key, ValueKey(editingKind));
        expect(identical(editor.model, viewer.model), true);
        expect(gpuScene.fixedView, false);
        // The editor's temporary free camera must not change the preference.
        expect(globalSetting.robotFixedView, true);
        expect(
          find.byKey(const ValueKey('robot-front-pick-surface')),
          findsNothing,
        );
        expect(find.text('模型加载失败，请重试'), findsNothing);
        await tester.tap(find.text('深海蓝'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('save-robot-colors')));
        await tester.pumpAndSettle();
        expect(find.byType(RobotColorEditor), findsNothing);
        expect(gpuScene.fixedView, true);
        expect(colors.colors.parts.values, everyElement(0x2563a6));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        colors.dispose();
        channel.dispose();
      }
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    },
  );
}
