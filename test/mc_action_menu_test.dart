import 'dart:async';
import 'package:ros_flutter_gui_app/service/app_remote_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ros_flutter_gui_app/basic/mc_action.dart';
import 'package:ros_flutter_gui_app/page/mc_action_menu.dart';
import 'package:ros_flutter_gui_app/generated/robot_interfaces/aimdk_msgs.dart'
    as aimdk;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('basic T1 sheet keeps both normal shape switches after refresh', (
    tester,
  ) async {
    final sent = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: McActionMenu(
        loadActions: () async => [
          ...RobotMove.quadruped.where((move) => move.id >= 10 && move.id <= 22),
          const RobotMove(999, 'CUSTOM_DANCE', '自定义跳舞'),
        ],
        readCurrent: () async => aimdk.McActionInfo(),
        sendAction: (move) async {
          sent.add(move.id);
          return const McActionFeedback(accepted: true, message: '接收');
        },
      )),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('all-mc-actions')));
    await tester.pumpAndSettle();
    for (var attempt = 0; attempt < 2; attempt++) {
      expect(tester.widget<GridView>(find.byType(GridView))
          .childrenDelegate.estimatedChildCount, 2);
      expect(find.textContaining('带旋转'), findsNothing);
      expect(find.textContaining('前空翻'), findsNothing);
      expect(find.text('自定义跳舞'), findsNothing);
      await tester.tap(find.byTooltip('刷新'));
      await tester.pumpAndSettle();
    }
    for (final label in ['切二足', '切四足']) {
      final entry = find.descendant(of: find.byType(GridView), matching: find.text(label));
      await tester.tap(entry);
      await tester.pump();
      await tester.tap(entry);
      await tester.pumpAndSettle();
    }
    expect(sent, [10, 20]);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'skills collapse on remote start and can be expanded while driving',
    (tester) async {
      final remote = AppRemoteController(
        isConnected: () => true,
        publish: (_) {},
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: McActionMenu(
              remote: remote,
              loadActions: () async => RobotMove.qSeries,
              readCurrent: () async => aimdk.McActionInfo(),
              sendAction: (_) async =>
                  const McActionFeedback(accepted: true, message: 'ok'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final all = find.byKey(const ValueKey('all-mc-actions'));
      final toggle = find.byKey(const ValueKey('mc-skills-expand-toggle'));
      expect(all.hitTestable(), findsOneWidget);
      remote.setInput(const RemoteInput(angular: 1));
      await tester.pumpAndSettle();
      expect(all.hitTestable(), findsNothing);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(all.hitTestable(), findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(all.hitTestable(), findsNothing);
      await tester.pumpWidget(const SizedBox());
      remote.dispose();
    },
  );

  testWidgets(
    'removed skill preferences fall back to basic lying and store actions',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'mcSkillSlots.qSeries': [
          '1002:BIPED_WALK_RUN',
          '1007:STAND_UP',
          '1012:BIPED_BLIND_TERRAIN',
          '1009:LIE_FACE_DOWN',
          '201:BIPED_STAND_DEFAULT',
        ],
      });
      final sent = <RobotMove>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: McActionMenu(
              loadActions: () async => RobotMove.qSeries,
              readCurrent: () async => aimdk.McActionInfo(),
              sendAction: (move) async {
                sent.add(move);
                return const McActionFeedback(accepted: true, message: '接收');
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('越障'), findsNothing);
      expect(find.text('俯卧'), findsNothing);
      for (final label in ['躺姿', '收纳']) {
        await tester.tap(find.text(label));
        await tester.pump();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      expect(sent.map((m) => m.key), [
        '1008:LYING_DEFAULT',
        '1001:STORE_DEFAULT',
      ]);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    },
  );
  testWidgets(
    'long press replaces a skill without executing and persists the layout',
    (tester) async {
      var sent = 0;
      Widget menu() => MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomRight,
            child: McActionMenu(
              loadActions: () async => RobotMove.qSeries,
              readCurrent: () async => aimdk.McActionInfo(),
              sendAction: (_) async {
                sent++;
                return const McActionFeedback(accepted: true, message: '已接收');
              },
            ),
          ),
        ),
      );
      await tester.pumpWidget(menu());
      await tester.pumpAndSettle();
      final primary = tester
          .widgetList<GameSkillButton>(find.byType(GameSkillButton))
          .firstWhere((b) => b.primary);
      await tester.tap(find.byWidget(primary));
      await tester.pump();
      final hold = await tester.startGesture(
        tester.getCenter(find.byWidget(primary)),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await hold.up();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('skill-replacement-picker')),
        findsOneWidget,
      );
      expect(sent, 0);
      expect(find.text('模仿动作'), findsNothing);
      final chosen = find.descendant(
        of: find.byKey(const ValueKey('skill-replacement-picker')),
        matching: find.text('倒地站起'),
      );
      await tester.tap(chosen);
      await tester.pumpAndSettle();
      expect(sent, 0);
      final replaced = tester
          .widgetList<GameSkillButton>(find.byType(GameSkillButton))
          .firstWhere((b) => b.primary);
      expect(replaced.move.id, 200);
      expect(
        (await SharedPreferences.getInstance())
            .getStringList('mcSkillSlots.qSeries')!
            .first,
        replaced.move.key,
      );
      await tester.tap(find.byWidget(replaced));
      await tester.pump();
      expect(sent, 0);
      await tester.tap(find.byWidget(replaced));
      await tester.pump();
      expect(sent, 1);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(menu());
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<GameSkillButton>(find.byType(GameSkillButton))
            .firstWhere((b) => b.primary)
            .move
            .id,
        200,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'availability preserves robot commands and excludes zero-valued diagnostics',
    () {
      final moves = RobotMove.available(
        aimdk.GetMcAvailableActionsResponse(
          commands: [
            aimdk.McActionCommand(
              action: const aimdk.McAction(value: 1007),
              actionDesc: 'STAND_UP',
            ),
            aimdk.McActionCommand(
              action: const aimdk.McAction(value: 0),
              actionDesc: 'TEST_PLATFORM',
            ),
            aimdk.McActionCommand(
              action: const aimdk.McAction(value: 302),
              actionDesc: 'BIPED_RECORD_UPPER',
            ),
          ],
        ),
      );
      expect(moves.map((m) => m.id), [1007, 302]);
      expect(moves.first.label, '站起');
      expect(moves.any((m) => m.id == 1013), isFalse);
    },
  );

  test('failed robot response is not reported as successful', () {
    final rejected = McActionFeedback.fromResponse(
      aimdk.SetMcActionResponse(
        response: aimdk.CommonTaskResponse(
          state: const aimdk.CommonState(value: 2, reason: 6),
        ),
      ),
    );
    expect(rejected.accepted, isFalse);
    expect(rejected.message, '机器人正在充电');
    final pending = McActionFeedback.fromResponse(
      aimdk.SetMcActionResponse(
        response: aimdk.CommonTaskResponse(
          taskId: 42,
          state: const aimdk.CommonState(value: 300),
        ),
      ),
    );
    expect(pending.accepted, isTrue);
    expect(pending.message, '请求已接收');
    expect(pending.taskId, 42);
  });

  testWidgets(
    'opening only reads; a tap sends once and locks pending requests',
    (tester) async {
      final result = Completer<McActionFeedback>();
      final sent = <RobotMove>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomRight,
              child: McActionMenu(
                loadActions: () async => [
                  RobotMove.qSeries.first,
                  RobotMove.qSeries[1],
                ],
                readCurrent: () async => aimdk.McActionInfo(
                  currentAction: const aimdk.McAction(value: 1),
                  actionDesc: 'PASSIVE_DEFAULT',
                ),
                sendAction: (move) {
                  sent.add(move);
                  return result.future;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(GameSkillButton), findsNWidgets(2));
      expect(sent, isEmpty);
      expect(find.text('坐下'), findsNothing);
      await tester.tap(find.text('站起'));
      await tester.pump();
      expect(sent, isEmpty);
      expect(find.textContaining('再次点击'), findsOneWidget);
      await tester.tap(find.text('站起'));
      await tester.pump();
      await tester.tap(find.text('站立'));
      await tester.pump();
      expect(sent.map((m) => m.id), [1007]);
      result.complete(
        const McActionFeedback(accepted: false, message: '机器人正在充电'),
      );
      await tester.pumpAndSettle();
      expect(find.text('机器人正在充电'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('机器人正在充电'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('portrait and landscape panels stay inside the screen', (
    tester,
  ) async {
    for (final size in [const Size(320, 640), const Size(760, 360)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: McActionMenu(
                    loadActions: () async => RobotMove.qSeries,
                    readCurrent: () async => aimdk.McActionInfo(),
                    sendAction: (_) async => const McActionFeedback(
                      accepted: true,
                      message: '请求已接收',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(find.byType(McActionMenu)).dy,
        greaterThanOrEqualTo(0),
      );
      await tester.pumpWidget(const SizedBox());
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
