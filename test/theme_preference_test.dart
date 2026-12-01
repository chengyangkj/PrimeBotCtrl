import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ros_flutter_gui_app/basic/joint_telemetry.dart';
import 'package:ros_flutter_gui_app/basic/urdf_model.dart';
import 'package:ros_flutter_gui_app/page/control_style.dart';
import 'package:ros_flutter_gui_app/page/urdf_viewer.dart';
import 'package:ros_flutter_gui_app/provider/them_provider.dart';

void main() {
  testWidgets(
    'cycles the whole theme, follows system and restores preference',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final theme = ThemeProvider();
      await theme.ready;
      final joints = JointTelemetry();
      final model = UrdfModel.parse(
        '<robot name="test"><link name="root"/></robot>',
      );
      late UrdfThreeScene scene;
      late Brightness brightness;
      late Color controls;
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: theme,
          child: Consumer<ThemeProvider>(
            builder: (_, provider, __) => MaterialApp(
              theme: ThemeData.light(),
              darkTheme: ThemeData.dark(),
              themeMode: provider.themeMode,
              home: Scaffold(
                body: UrdfViewer(
                  model: model,
                  joints: joints,
                  surfaceBuilder: (context, value) {
                    scene = value;
                    brightness = Theme.of(context).brightness;
                    controls = controlSurface(context);
                    return const SizedBox.expand();
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(theme.themeMode, ThemeMode.dark);
      final original = scene;
      final camera = scene.camera.position.storage.toList();
      final darkControls = controls;
      final toggle = find.byKey(const ValueKey('robot-appearance-toggle'));
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(theme.themeMode, ThemeMode.light);
      expect(brightness, Brightness.light);
      expect(scene.skyMaterial.uniforms['uDark']['value'], 0.0);
      expect(controls, isNot(darkControls));
      expect(identical(scene, original), true);
      expect(scene.camera.position.storage.toList(), camera);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(theme.themeMode, ThemeMode.system);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(brightness, Brightness.dark);
      expect(scene.skyMaterial.uniforms['uDark']['value'], 1.0);
      expect(controls, darkControls);
      final restored = ThemeProvider();
      await restored.ready;
      expect(restored.themeMode, ThemeMode.system);
      restored.dispose();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(theme.themeMode, ThemeMode.dark);
      await tester.pumpWidget(const SizedBox());
      joints.dispose();
      theme.dispose();
    },
  );

  test(
    'loading saved mode cannot overwrite a new selection; latest write wins',
    () async {
      SharedPreferences.setMockInitialValues({
        'themeMode': ThemeMode.light.index,
      });
      final theme = ThemeProvider();
      final first = theme.updateThemeMode(ThemeMode.dark.index);
      final last = theme.updateThemeMode(ThemeMode.system.index);
      await theme.ready;
      await first;
      await last;
      expect(theme.themeMode, ThemeMode.system);
      final restored = ThemeProvider();
      await restored.ready;
      expect(restored.themeMode, ThemeMode.system);
      restored.dispose();
      theme.dispose();
    },
  );
}
