import 'dart:typed_data';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:three_js/three_js.dart' as three;
import 'package:ros_flutter_gui_app/basic/robot_colors.dart';
import 'package:ros_flutter_gui_app/basic/urdf_model.dart';
import 'package:ros_flutter_gui_app/basic/joint_telemetry.dart';
import 'package:ros_flutter_gui_app/display/urdf_three_scene.dart';
import 'package:ros_flutter_gui_app/page/urdf_viewer.dart';
import 'package:ros_flutter_gui_app/page/robot_color_editor.dart';
import 'package:ros_flutter_gui_app/provider/robot_color_provider.dart';

UrdfModel _model([String name = 'q1-test']) => UrdfModel.parse(
  '''<robot name="$name">
  <link name="body"><visual><geometry><mesh filename="body.STL"/></geometry></visual></link>
  <link name="left_hip_roll_link"><visual><geometry><mesh filename="left_hip_roll_link.STL"/></geometry></visual></link>
  <link name="right_hip_roll_link"><visual><geometry><mesh filename="right_hip_roll_link.STL"/></geometry></visual></link>
  <joint name="left" type="fixed"><parent link="body"/><child link="left_hip_roll_link"/></joint>
  <joint name="right" type="fixed"><parent link="body"/><child link="right_hip_roll_link"/></joint>
  </robot>''',
  meshes: {
    for (final mesh in [
      'body.stl',
      'left_hip_roll_link.stl',
      'right_hip_roll_link.stl',
    ])
      mesh: UrdfMesh(
        Float32List.fromList([0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1]),
      ),
  },
);

int _color(UrdfThreeScene scene, String link) =>
    (scene.links[link]!.children.single as three.Mesh).material!.color.getHex();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'rotating housings are joints while limb shells remain body parts',
    () async {
      final q1 = RobotColorPart.forModel(await UrdfModel.load('q1'));
      final t1 = RobotColorPart.forModel(await UrdfModel.load('t1'));
      final qGroups = {for (final part in q1) part.visual.mesh: part.group};
      final tGroups = {for (final part in t1) part.visual.mesh: part.group};
      for (final mesh in [
        'left_hip_pitch_link.stl',
        'left_hip_roll_link.stl',
        'left_shoulder_pitch_link.stl',
        'left_ankle_pitch_link.stl',
      ]) {
        expect(qGroups[mesh], RobotColorGroup.joints);
      }
      for (final mesh in [
        'left_hip_yaw_link.stl',
        'left_knee_link.stl',
        'left_shoulder_yaw_link.stl',
        'left_elbow_link.stl',
        'left_ankle_roll_link.stl',
      ]) {
        expect(qGroups[mesh], RobotColorGroup.body);
      }
      expect(tGroups['fl_hip_roll_link.stl'], RobotColorGroup.joints);
      expect(tGroups['fl_hip_pitch_link.stl'], RobotColorGroup.body);
      expect(tGroups['fl_knee_link.stl'], RobotColorGroup.body);
    },
  );

  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'standalone color button waits for the current model and opens its editor',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final provider = RobotColorProvider();
      await provider.ready;
      var opened = 0;
      Widget page(UrdfModel? model) => ChangeNotifierProvider.value(
        value: provider,
        child: MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topRight,
              child: RobotColorButton(model: model, onOpen: () => opened++),
            ),
          ),
        ),
      );
      await tester.pumpWidget(page(null));
      final button = find.byKey(const ValueKey('robot-color-editor-toggle'));
      expect(tester.widget<IconButton>(button).onPressed, isNull);
      final model = _model();
      await tester.pumpWidget(page(model));
      expect(find.byType(PopupMenuButton<String>), findsNothing);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(opened, 1);
      expect(
        tester.widget<RobotColorEditor>(find.byType(RobotColorEditor)).model,
        same(model),
      );
      expect(find.text('Q1'), findsNothing);
      expect(find.text('T1'), findsNothing);
      await tester.tap(find.byTooltip('Cancel editing'));
      await tester.pumpAndSettle();
      expect(find.byType(RobotColorEditor), findsNothing);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ocean'));
      await tester.pumpAndSettle();
      expect(provider.colors.parts.values, everyElement(0x2563a6));
      await tester.pumpWidget(page(_model('t1-test')));
      await tester.pumpAndSettle();
      expect(find.byType(RobotColorEditor), findsNothing);
      expect(provider.colors.parts, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      provider.dispose();
    },
  );

  test(
    'preview is temporary; saved group and model-specific colors restore',
    () async {
      SharedPreferences.setMockInitialValues({});
      final provider = RobotColorProvider();
      await provider.ready;
      provider.preview(RobotColors(body: 0x112233));
      provider.cancelPreview();
      expect(provider.colors.body, isNull);
      final part = RobotColorPart.forModel(_model())[1];
      final colors = RobotColors(
        body: 0x112233,
        joints: 0x445566,
      ).withPart(part.key, 0xabcdef);
      await provider.save(colors);
      final restored = RobotColorProvider();
      await restored.ready;
      expect(restored.colors.body, 0x112233);
      expect(restored.colors.joints, 0x445566);
      expect(restored.colors.colorFor(part), 0xabcdef);
      expect(
        restored.colors.colorFor(RobotColorPart.forModel(_model('t1-test'))[1]),
        0x445566,
      );
      expect(
        colors
            .withGroup(
              RobotColorGroup.joints,
              0x778899,
              RobotColorPart.forModel(_model()),
            )
            .parts,
        isEmpty,
      );
      provider.dispose();
      restored.dispose();
    },
  );

  test(
    'corrupted or invalid saved colors preserve original materials',
    () async {
      SharedPreferences.setMockInitialValues({
        RobotColorProvider.preferenceKey: '{broken',
      });
      final provider = RobotColorProvider();
      await provider.ready;
      expect(provider.colors.body, isNull);
      final colors = RobotColors.fromJson({
        'body': -1,
        'joints': 'red',
        'parts': {'bad': 0x1000000},
      });
      expect(colors.parts, isEmpty);
      final part = RobotColorPart.forModel(_model()).first;
      expect(colors.colorFor(part), part.visual.color & 0xffffff);
      provider.dispose();
    },
  );

  test(
    'parts with identical original colors can change independently without rebuilding geometry',
    () {
      final model = _model();
      final scene = UrdfThreeScene(model);
      addTearDown(scene.dispose);
      final parts = RobotColorPart.forModel(model);
      final mesh =
          scene.links['left_hip_roll_link']!.children.single as three.Mesh;
      final other =
          scene.links['right_hip_roll_link']!.children.single as three.Mesh;
      final originalMaterial = mesh.material;
      expect(identical(mesh.material, other.material), true);
      final geometry = mesh.geometry;
      final camera = scene.camera.position.storage.toList();
      scene.setColors(
        RobotColors(
          body: 0x112233,
          joints: 0x445566,
        ).withPart(parts[1].key, 0xaabbcc),
      );
      expect(_color(scene, 'body'), 0x112233);
      expect(_color(scene, 'left_hip_roll_link'), 0xaabbcc);
      expect(_color(scene, 'right_hip_roll_link'), 0x445566);
      expect(identical(mesh.geometry, geometry), true);
      expect(scene.camera.position.storage.toList(), camera);
      scene.setColors(RobotColors());
      expect(identical(mesh.material, originalMaterial), true);
      expect(identical(mesh.material, other.material), true);
      expect(
        _color(scene, 'left_hip_roll_link'),
        parts[1].visual.color & 0xffffff,
      );
    },
  );

  testWidgets(
    'landscape editor previews, cancels, edits a part and saves across restart',
    (tester) async {
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final provider = RobotColorProvider();
      await provider.ready;
      final joints = JointTelemetry();
      final model = _model();
      late UrdfThreeScene scene;
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: MaterialApp(
            home: Scaffold(
              body: UrdfViewer(
                model: model,
                joints: joints,
                surfaceBuilder: (_, value) {
                  scene = value;
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        ),
      );
      final originalScene = scene;
      final originalColor = _color(scene, 'body');
      final button = find.byKey(const ValueKey('robot-color-editor-toggle'));
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ocean'));
      await tester.pumpAndSettle();
      expect(_color(scene, 'body'), 0x2563a6);
      expect(_color(scene, 'left_hip_roll_link'), 0x2563a6);
      final previewYaw = scene.yaw;
      final drag = await tester.startGesture(const Offset(200, 180));
      await drag.moveBy(const Offset(50, 0));
      await drag.up();
      expect(scene.yaw, isNot(previewYaw));
      expect(_color(scene, 'body'), 0x2563a6);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(_color(scene, 'body'), originalColor);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ocean'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Part'));
      await tester.tap(find.text('Part'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('robot-color-part-selector')),
      );
      await tester.tap(find.byKey(const ValueKey('robot-color-part-selector')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('robot-color-parts-list')),
        findsOneWidget,
      );
      expect(
        ModalRoute.of(tester.element(find.byType(UrdfViewer)))!.isCurrent,
        true,
      );
      await tester.tap(
        find.byKey(
          ValueKey(
            'robot-color-part-${RobotColorPart.forModel(model).first.key}',
          ),
        ),
      );
      await tester.pumpAndSettle();

      final wheel = find.byKey(const ValueKey('robot-color-wheel'));
      await tester.ensureVisible(wheel);
      final desired = HSVColor.fromColor(const Color(0xffaabbcc));
      final radius = tester.getSize(wheel).width / 2 - 10;
      final angle = desired.hue * math.pi / 180;
      await tester.tapAt(
        tester.getCenter(wheel) +
            Offset(math.cos(angle), math.sin(angle)) *
                radius *
                desired.saturation,
      );
      await tester.pumpAndSettle();
      tester
          .widget<Slider>(find.byKey(const ValueKey('robot-color-value')))
          .onChanged!(desired.value);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(_color(scene, 'body'), 0xaabbcc);
      expect(_color(scene, 'left_hip_roll_link'), 0x2563a6);
      await tester.tap(find.byKey(const ValueKey('save-robot-colors')));
      await tester.pumpAndSettle();
      expect(identical(scene, originalScene), true);
      final restored = RobotColorProvider();
      await restored.ready;
      expect(
        restored.colors.colorFor(RobotColorPart.forModel(model).first),
        0xaabbcc,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      restored.dispose();
      provider.dispose();
      joints.dispose();
    },
  );
}
