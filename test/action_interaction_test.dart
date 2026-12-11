import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ros_flutter_gui_app/basic/mc_action.dart';
import 'package:ros_flutter_gui_app/page/damping_button.dart';
import 'package:ros_flutter_gui_app/page/mc_action_menu.dart';
import 'package:ros_flutter_gui_app/service/action_tap_gate.dart';
import 'package:ros_flutter_gui_app/generated/robot_interfaces/aimdk_msgs.dart'
    as aimdk;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('second tap must match and occur within three seconds', () {
    var now = DateTime(2026);
    final gate = ActionTapGate(now: () => now);
    expect(gate.confirm('walk'), false);
    expect(gate.confirm('stand'), false);
    expect(gate.confirm('stand'), true);
    expect(gate.confirm('walk'), false);
    now = now.add(const Duration(seconds: 3));
    expect(gate.confirm('walk'), false);
    expect(gate.confirm('walk'), true);
    expect(gate.confirm('walk'), false);
  });
  testWidgets(
    'damping fills left to right; early release cancels, one second sends once',
    (tester) async {
      var sent = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DampingButton(
              sendDamping: () async {
                sent++;
                return const McActionFeedback(accepted: true, message: '请求已接收');
              },
            ),
          ),
        ),
      );
      final button = find.byKey(const ValueKey('damping-mode-button'));
      final first = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(sent, 0);
      expect(
        tester
            .widget<FractionallySizedBox>(
              find.byKey(const ValueKey('damping-hold-progress')),
            )
            .widthFactor,
        closeTo(0.5, 0.02),
      );
      await first.up();
      await tester.pump();
      expect(
        tester
            .widget<FractionallySizedBox>(
              find.byKey(const ValueKey('damping-hold-progress')),
            )
            .widthFactor,
        0,
      );
      final held = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      expect(sent, 0);
      await tester.pump(const Duration(milliseconds: 100));
      expect(sent, 1);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      expect(sent, 1);
      await held.up();
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'common and all action entries require two taps, without a blocking dialog',
    (tester) async {
      var sent = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomRight,
              child: McActionMenu(
                loadActions:
                    () async => const [
                      RobotMove(2, 'DAMPING_DEFAULT', '紧急停止', common: true),
                    ],
                readCurrent: () async => aimdk.McActionInfo(),
                sendAction: (_) async {
                  sent++;
                  return const McActionFeedback(
                    accepted: true,
                    message: '请求已接收',
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('紧急停止'));
      await tester.pump();
      expect(sent, 0);
      expect(find.textContaining('再次点击'), findsOneWidget);
      expect(find.textContaining('摔倒'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.text('紧急停止'));
      await tester.pump();
      expect(sent, 1);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('all-mc-actions')));
      await tester.pumpAndSettle();
      final action = find.descendant(
        of: find.byType(GridView),
        matching: find.text('紧急停止'),
      );
      await tester.tap(action);
      await tester.pump();
      expect(sent, 1);
      await tester.tap(action);
      await tester.pump();
      expect(sent, 2);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    },
  );
}
