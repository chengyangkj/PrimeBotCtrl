import 'dart:math' as math;
import 'package:three_js/three_js.dart' as three;
import 'package:vector_math/vector_math_64.dart' as vm;

class WaterContact {
  const WaterContact(this.x, this.y, this.rx, this.ry);
  final double x, y, rx, ry;
}

/// Finite ripple history in world coordinates, viewed from a stationary robot.
class RobotWater {
  RobotWater(this.material) {
    material.uniforms.addAll({
      'uTravel': {'value': three.Vector2()},
      'uRipples': {'value': ripples},
      'uLife': {'value': life},
    });
  }
  final three.ShaderMaterial material;
  final ripples = List.generate(16, (_) => three.Vector4());
  final life = List.generate(16, (_) => three.Vector4());
  final travel = vm.Vector2.zero();
  List<WaterContact> contacts = const [];
  double _elapsed = 0, _sinceEmission = 2;
  int _next = 0;

  void animate(double dt, double forward, double lateral, double yaw) {
    dt = dt.clamp(0.0, 0.1);
    _elapsed += dt;
    final moving = math.sqrt(forward * forward + lateral * lateral) > 0.025;
    // Ignore odometry noise at rest for both emission and surface travel.
    if (moving) {
      travel.x += (forward * math.cos(yaw) - lateral * math.sin(yaw)) * dt;
      travel.y += (forward * math.sin(yaw) + lateral * math.cos(yaw)) * dt;
    }
    (material.uniforms['uTravel']['value'] as three.Vector2).setValues(
      travel.x,
      travel.y,
    );
    _sinceEmission += dt;
    if (_sinceEmission >= (moving ? 0.28 : 1.2)) {
      for (final contact in contacts.take(4)) {
        ripples[_next].setValues(
          contact.x + travel.x,
          contact.y + travel.y,
          contact.rx,
          contact.ry,
        );
        life[_next].setValues(_elapsed, 1, moving ? 1 : 0.55, 0);
        _next = (_next + 1) % ripples.length;
      }
      _sinceEmission = 0;
    }
    material.uniforms['uTime']['value'] = _elapsed;
  }
}
