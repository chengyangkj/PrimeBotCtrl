import 'package:flutter_test/flutter_test.dart';
import 'package:ros_flutter_gui_app/service/app_remote_controller.dart';

void main() {
  testWidgets(
    'input publishes immediately without a mode request or state, then at 20 Hz',
    (tester) async {
      final packets = <RemoteInput>[];
      final remote = AppRemoteController(
        isConnected: () => true,
        publish: packets.add,
      );
      remote.setInput(RemoteInput.normalized(0.1, 0.2, -0.3));
      expect(remote.phase, RemotePhase.driving);
      expect(packets.length, 1);
      await tester.pump(const Duration(milliseconds: 200));
      expect(packets.length, 5);
      expect(
        packets.every(
          (p) => p.forward == 0.1 && p.lateral == 0.2 && p.angular == -0.3,
        ),
        isTrue,
      );
      remote.setInput(const RemoteInput());
      await tester.pump(const Duration(milliseconds: 350));
      expect(packets.where((p) => p.isZero).length, 6);
      final count = packets.length;
      await tester.pump(const Duration(seconds: 1));
      expect(packets.length, count);
      remote.dispose();
    },
  );

  testWidgets(
    'latest input is clamped and used without interrupting the publishing timer',
    (tester) async {
      final packets = <RemoteInput>[];
      final remote = AppRemoteController(
        isConnected: () => true,
        publish: packets.add,
      );
      remote.setInput(RemoteInput.normalized(0.2, 0, 0));
      remote.setInput(
        const RemoteInput(forward: 2, lateral: -2, angular: 0.05),
      );
      await tester.pump(AppRemoteController.period);
      expect(packets.last.forward, 1);
      expect(packets.last.lateral, -1);
      expect(packets.last.angular, 0);
      remote.dispose();
    },
  );

  testWidgets('repeated stop latches held input until neutral', (tester) async {
    final packets = <RemoteInput>[];
    final remote = AppRemoteController(
      isConnected: () => true,
      publish: packets.add,
    );
    remote.setInput(RemoteInput.normalized(0.4, 0, 0));
    remote.stop();
    remote.stop();
    remote.setInput(RemoteInput.normalized(0.8, 0, 0));
    await tester.pump(const Duration(seconds: 1));
    expect(packets.where((p) => !p.isZero).length, 1);
    remote.setInput(const RemoteInput());
    remote.setInput(RemoteInput.normalized(0.2, 0, 0));
    expect(packets.last.forward, 0.2);
    remote.dispose();
  });

  testWidgets(
    'connection loss cancels input and does not replay it on reconnect',
    (tester) async {
      var connected = true;
      final packets = <RemoteInput>[];
      final remote = AppRemoteController(
        isConnected: () => connected,
        publish: packets.add,
      );
      remote.setInput(RemoteInput.normalized(0.4, 0, 0));
      connected = false;
      await tester.pump(AppRemoteController.period);
      expect(remote.phase, RemotePhase.error);
      expect(remote.message, '遥控连接中断');
      connected = true;
      remote.setInput(RemoteInput.normalized(0.8, 0, 0));
      await tester.pump(const Duration(seconds: 1));
      expect(packets.length, 1);
      remote.setInput(const RemoteInput());
      remote.setInput(RemoteInput.normalized(0.2, 0, 0));
      expect(packets.last.forward, 0.2);
      remote.dispose();
    },
  );

  testWidgets(
    'disconnected input and send errors produce one error per gesture',
    (tester) async {
      var connected = false;
      var notifications = 0;
      final remote = AppRemoteController(
        isConnected: () => connected,
        publish: (_) => throw StateError('closed'),
      );
      remote.addListener(() => notifications++);
      remote.setInput(RemoteInput.normalized(1, 0, 0));
      expect(remote.message, '请先连接机器人');
      for (var i = 0; i < 20; i++) {
        remote.setInput(RemoteInput.normalized(1, 0, 0));
      }
      expect(notifications, 1);
      connected = true;
      remote.setInput(const RemoteInput());
      remote.setInput(RemoteInput.normalized(1, 0, 0));
      expect(remote.phase, RemotePhase.error);
      await tester.pump(const Duration(seconds: 1));
      expect(remote.phase, RemotePhase.error);
      remote.dispose();
    },
  );
}
