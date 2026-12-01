import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ros_flutter_gui_app/basic/mc_action.dart';
import 'package:ros_flutter_gui_app/basic/robot_identity.dart';
import 'package:ros_flutter_gui_app/generated/robot_interfaces/aimdk_msgs.dart'
    as aimdk;
import 'package:ros_flutter_gui_app/page/mc_action_menu.dart';
import 'package:ros_flutter_gui_app/page/damping_button.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('official series wins; available commands provide a fallback', () {
    expect(RobotIdentity.detect(series: 'Q1').family, RobotFamily.qSeries);
    expect(RobotIdentity.detect(series: 'Q2').displayName, 'Q2');
    expect(
      RobotIdentity.detect(
        moves: RobotMove.quadruped.where((m) => m.id >= 100).toList(),
      ).family,
      RobotFamily.quadruped,
    );
    expect(
      RobotIdentity.detect(moves: RobotMove.biped).family,
      RobotFamily.biped,
    );
    expect(
      RobotIdentity.detect(moves: RobotMove.qSeries).family,
      RobotFamily.qSeries,
    );
    expect(RobotIdentity.detect().family, RobotFamily.unknown);
    final available = RobotMove.available(
      aimdk.GetMcAvailableActionsResponse(
        commands: [
          aimdk.McActionCommand(
            action: const aimdk.McAction(value: 101),
            actionDesc: 'QUADRUPED_STAND_DEFAULT',
          ),
          aimdk.McActionCommand(
            action: const aimdk.McAction(value: 107),
            actionDesc: 'QUADRUPED_LOCOMOTION_HANDSHAKE',
          ),
        ],
      ),
    );
    expect(available.map((move) => move.common), [true, true]);
    expect(available.first.label, contains('四足'));
    expect(available.any((move) => move.id >= 1000), isFalse);
  });

  testWidgets(
    'menu identifies Q2 via service callback; failure falls back to quadruped commands',
    (tester) async {
      for (final available in [
        RobotMove.qSeries.take(2).toList(),
        RobotMove.quadruped.where((m) => m.id == 101).toList(),
      ]) {
        final quad = available.first.id == 101;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomRight,
                child: McActionMenu(
                  loadActions: () async => available,
                  readIdentity: () async {
                    if (quad) throw StateError('no identity service');
                    return const RobotIdentity(series: 'Q2');
                  },
                  readCurrent: () async => aimdk.McActionInfo(),
                  sendAction:
                      (_) async => const McActionFeedback(
                        accepted: true,
                        message: '请求已接收',
                      ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(quad ? '四足机器人' : 'Q2'), findsNothing);
        await tester.tap(find.byKey(const ValueKey('all-mc-actions')));
        await tester.pumpAndSettle();
        expect(find.text('全部动作 · ${quad ? '四足机器人' : 'Q2'}'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  testWidgets(
    'damping button waits for service response and reports rejection',
    (tester) async {
      var sent = 0;
      final reply = Completer<McActionFeedback>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DampingButton(
              sendDamping: () {
                sent++;
                return reply.future;
              },
            ),
          ),
        ),
      );
      final held = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('damping-mode-button'))),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(sent, 1);
      expect(find.byType(AlertDialog), findsNothing);
      await held.up();
      reply.complete(
        const McActionFeedback(accepted: false, message: '机器人正在充电'),
      );
      await tester.pumpAndSettle();
      expect(find.text('阻尼模式：机器人正在充电'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('阻尼模式：机器人正在充电'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
