import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:ros_flutter_gui_app/basic/mc_action.dart';
import 'package:ros_flutter_gui_app/basic/robot_identity.dart';
import 'package:ros_flutter_gui_app/generated/robot_interfaces/aimdk_msgs.dart'
    as aimdk;
import 'package:ros_flutter_gui_app/l10n/app_localizations.dart';
import 'package:ros_flutter_gui_app/page/gamepad_widget.dart';
import 'package:ros_flutter_gui_app/page/mc_action_menu.dart';
import 'package:ros_flutter_gui_app/page/damping_button.dart';
import 'package:ros_flutter_gui_app/page/robot_status_bar.dart';
import 'package:ros_flutter_gui_app/provider/ros_channel.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('joystick is normalized and pointer cancel emits neutral', (
    tester,
  ) async {
    final values = <Offset>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GameJoystick(size: 120, label: '移动', onChanged: values.add),
        ),
      ),
    );
    final center = tester.getCenter(find.byType(GameJoystick));
    final touch = await tester.startGesture(center);
    await touch.moveTo(center + const Offset(90, -70));
    await tester.pump();
    expect(values.last.distance, closeTo(1, 0.0001));
    expect(values.last.dy, lessThan(0));
    await touch.cancel();
    await tester.pump();
    expect(values.last, Offset.zero);
  });
  testWidgets(
    'default HUD shows joysticks, common circles and all-action popup; renders portrait and landscape',
    (tester) async {
      final channel = RosChannel(autoConnect: false);
      final boundary = GlobalKey();
      for (final size in [const Size(760, 360), const Size(320, 640)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          Provider.value(
            value: channel,
            child: MaterialApp(
              theme: ThemeData(
                colorScheme: ColorScheme.fromSeed(
                  seedColor: Colors.blue,
                  brightness: Brightness.dark,
                ),
              ),
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: RepaintBoundary(
                  key: boundary,
                  child: Stack(
                    children: [
                      const Positioned.fill(
                        child: ColoredBox(color: Color(0xff20262f)),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        child: RobotStatusBar(channel: channel),
                      ),
                      const GamepadWidget(),
                      Positioned(
                        left: size.width < 540 ? 10 : 174,
                        bottom: size.width < 540 ? 295 : 18,
                        child: DampingButton(
                          sendDamping:
                              () async => const McActionFeedback(
                                accepted: true,
                                message: '接收',
                              ),
                        ),
                      ),
                      Positioned(
                        right: 12,
                        bottom: 12,
                        child: McActionMenu(
                          loadActions: () async => RobotMove.qSeries,
                          readIdentity:
                              () async => const RobotIdentity(series: 'Q1'),
                          readCurrent: () async => aimdk.McActionInfo(),
                          sendAction:
                              (_) async => const McActionFeedback(
                                accepted: true,
                                message: '接收',
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(GameJoystick), findsNWidgets(2));
        expect(find.byType(GameSkillButton), findsNWidgets(5));
        expect(find.text('走跑'), findsOneWidget);
        expect(find.text('仰躺'), findsOneWidget);
        expect(find.text('躺姿'), findsNothing);
        expect(find.text('模仿动作'), findsNothing);
        expect(find.text('手动控制'), findsNothing);
        expect(find.text('推动摇杆开始移动'), findsNothing);
        final turnRect = tester.getRect(
          find.byKey(const ValueKey('rotation-joystick')),
        );
        final skills =
            tester
                .widgetList<GameSkillButton>(find.byType(GameSkillButton))
                .toList();
        for (final skill in skills) {
          final rect = tester.getRect(find.byWidget(skill));
          expect(rect.overlaps(turnRect), isFalse);
          expect(
            rect.left < turnRect.left || rect.bottom < turnRect.top,
            isTrue,
          );
        }
        expect(tester.takeException(), isNull);
        for (final key in ['movement-joystick', 'rotation-joystick']) {
          final rect = tester.getRect(find.byKey(ValueKey(key)));
          expect(rect.right, lessThanOrEqualTo(size.width));
          expect(rect.bottom, lessThanOrEqualTo(size.height));
        }
        await tester.runAsync(() async {
          final image = await (boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File(
            '/tmp/primebot-game-${size.width > 500 ? 'landscape' : 'portrait'}.png',
          ).writeAsBytesSync(bytes!.buffer.asUint8List());
          image.dispose();
        });
        final joystick = find.byKey(const ValueKey('movement-joystick'));
        final held = await tester.startGesture(
          tester.getCenter(joystick) + const Offset(0, -24),
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('all-mc-actions')));
        await tester.pumpAndSettle();
        expect(find.text('全部动作 · Q1'), findsOneWidget);
        expect(find.byType(GridView), findsOneWidget);
        final grid = tester.widget<GridView>(find.byType(GridView));
        expect(
          grid.childrenDelegate.estimatedChildCount,
          RobotMove.qSeries.where((m) => !m.symbol.contains('MIMIC')).length,
        );
        expect(find.text('模仿动作'), findsNothing);
        final knob = tester.widget<Transform>(
          find.descendant(of: joystick, matching: find.byType(Transform)),
        );
        expect(knob.transform.getTranslation().x, 0);
        expect(knob.transform.getTranslation().y, 0);
        await held.cancel();
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
      await channel.destroyConnection();
      channel.dispose();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    },
  );
  testWidgets(
    'background resets an active joystick and ignores the old pointer',
    (tester) async {
      final channel = RosChannel(autoConnect: false);
      await tester.pumpWidget(
        Provider.value(
          value: channel,
          child: const MaterialApp(home: Scaffold(body: GamepadWidget())),
        ),
      );
      final joystick = find.byKey(const ValueKey('movement-joystick'));
      final center = tester.getCenter(joystick);
      final held = await tester.startGesture(center + const Offset(0, -30));
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await held.moveTo(center + const Offset(0, -40));
      await tester.pump();
      final knob = tester.widget<Transform>(
        find.descendant(of: joystick, matching: find.byType(Transform)),
      );
      expect(knob.transform.getTranslation().x, 0);
      expect(knob.transform.getTranslation().y, 0);
      await held.cancel();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      channel.dispose();
    },
  );
}
