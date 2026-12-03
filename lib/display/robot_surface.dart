import 'dart:math' as math;
import 'package:three_js/three_js.dart' as three;
import 'package:vector_math/vector_math_64.dart' as vm;

class SurfaceContact {
  const SurfaceContact(this.x, this.y, this.rx, this.ry, {this.key = ''});
  final double x, y, rx, ry;
  final String key;
}

class _Footstep {
  _Footstep(this.contact, this.x, this.y);
  final SurfaceContact contact;
  final double x, y;
  double age = 0;
}

/// Contact dents follow the feet; previous impressions stay in ground coordinates.
class RobotSurface {
  RobotSurface(this.material) {
    material.uniforms.addAll({
      'uTravel': {'value': three.Vector2()},
      'uMotion': {'value': 0.0},
      'uContacts': {'value': contactUniforms},
      'uTrail': {'value': trailUniforms},
      'uTrailLife': {'value': trailLife},
    });
  }
  final three.ShaderMaterial material;
  final contactUniforms = List.generate(4, (_) => three.Vector4());
  final trailUniforms = List.generate(16, (_) => three.Vector4());
  final trailLife = List<double>.filled(16, 0);
  final travel = vm.Vector2.zero();
  final _trail = <_Footstep>[];
  Map<String, _Footstep> _active = {};
  List<SurfaceContact> contacts = const [];

  void _leaveFootstep(_Footstep step) {
    _trail.add(step);
    if (_trail.length > trailUniforms.length) _trail.removeAt(0);
  }

  void animate(double dt, double forward, double lateral, double yaw) {
    dt = dt.clamp(0.0, 0.1);
    final moving = math.sqrt(forward * forward + lateral * lateral) > 0.025;
    material.uniforms['uMotion']['value'] = moving ? 1.0 : 0.0;
    if (moving) {
      travel.x += (forward * math.cos(yaw) - lateral * math.sin(yaw)) * dt;
      travel.y += (forward * math.sin(yaw) + lateral * math.cos(yaw)) * dt;
    }
    (material.uniforms['uTravel']['value'] as three.Vector2).setValues(
      travel.x,
      travel.y,
    );
    for (final step in _trail) {
      step.age += dt;
    }
    _trail.removeWhere((step) => step.age >= 4);

    final next = <String, _Footstep>{};
    for (var i = 0; i < contactUniforms.length; i++) {
      if (i >= contacts.length) {
        contactUniforms[i].setValues(0, 0, 0, 0);
        continue;
      }
      final contact = contacts[i];
      contactUniforms[i].setValues(
        contact.x,
        contact.y,
        math.max(contact.rx, 0.035),
        math.max(contact.ry, 0.035),
      );
      final key = contact.key.isEmpty ? '$i' : contact.key;
      final x = contact.x + travel.x, y = contact.y + travel.y;
      final previous = _active.remove(key);
      // A planted foot stays at its original world position until it lifts.
      // Continuous wheel/foot contact also leaves impressions along its path.
      if (previous != null &&
          math.sqrt(math.pow(x - previous.x, 2) + math.pow(y - previous.y, 2)) <
              math.max(0.24, contact.rx * 3.5)) {
        next[key] = previous;
      } else {
        if (previous != null) _leaveFootstep(previous);
        next[key] = _Footstep(contact, x, y);
      }
    }
    for (final step in _active.values) {
      _leaveFootstep(step);
    }
    _active = next;
    for (var i = 0; i < trailUniforms.length; i++) {
      if (i >= _trail.length) {
        trailUniforms[i].setValues(0, 0, 0, 0);
        trailLife[i] = 0;
        continue;
      }
      final step = _trail[i];
      trailUniforms[i].setValues(
        step.x,
        step.y,
        math.max(step.contact.rx, 0.035),
        math.max(step.contact.ry, 0.035),
      );
      final t = (step.age / 4).clamp(0.0, 1.0);
      trailLife[i] = 1 - t * t * (3 - 2 * t);
    }
  }
}
