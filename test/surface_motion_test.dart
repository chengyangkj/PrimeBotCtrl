import 'package:flutter_test/flutter_test.dart';
import 'package:ros_flutter_gui_app/basic/surface_motion.dart';

void main() {
  testWidgets(
    'measured velocity wins and expired input cannot keep water moving',
    (tester) async {
      final motion = SurfaceMotion();
      motion.receiveInput(1, 0);
      expect(motion.value.estimated, true);
      expect(motion.value.forward, 0.7);
      motion.receiveVelocity(0.2, -0.1);
      expect(motion.value.estimated, false);
      motion.receiveInput(-1, 0);
      expect(motion.value.forward, 0.2);
      await tester.pump(const Duration(seconds: 3));
      expect(motion.value.forward, 0);
      motion.receiveInput(-1, 0);
      expect(motion.value.forward, -0.7);
      motion.clear();
      expect(motion.value.forward, 0);
      motion.dispose();
    },
  );
}
