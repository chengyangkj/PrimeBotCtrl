import 'dart:math' as math;
import 'dart:typed_data';
import 'package:three_js/three_js.dart' as three;
import 'package:vector_math/vector_math_64.dart' as vm;
import '../basic/urdf_model.dart';

/// Magnetic connector and a ground-fading cable. Buffers are reused across poses.
class RobotChargingEffect {
  RobotChargingEffect(UrdfModel model) {
    final q1 = model.name.toLowerCase().startsWith('q1');
    link = q1 && model.visuals.containsKey('torso_link')
        ? 'torso_link'
        : model.root;
    final min = vm.Vector3.all(double.infinity);
    final max = vm.Vector3.all(double.negativeInfinity);
    for (final visual in model.visuals[link] ?? <UrdfVisual>[]) {
      final mesh = model.meshes[visual.mesh];
      if (mesh == null) continue;
      final points = mesh.supportPoints;
      if (points == null) continue;
      for (var i = 0; i < points.length; i += 3) {
        final point = visual.origin.transform3(
          vm.Vector3(points[i], points[i + 1], points[i + 2]),
        );
        for (var axis = 0; axis < 3; axis++) {
          min[axis] = math.min(min[axis], point[axis]);
          max[axis] = math.max(max[axis], point[axis]);
        }
      }
    }
    if (!min.x.isFinite) {
      min.setValues(-0.08, -0.08, 0);
      max.setValues(0.08, 0.08, 0.16);
    }
    final outside = q1
        ? vm.Vector3(
            min.x - 0.004,
            (min.y + max.y) / 2,
            // Rear contact array, below the small upper rectangular recess.
            0.082.clamp(min.z, max.z),
          )
        : vm.Vector3((min.x + max.x) / 2, min.y - 0.004, (min.z + max.z) / 2);
    localDirection = q1 ? vm.Vector3(-1, 0, 0) : vm.Vector3(0, -1, 0);
    localPort = _surfacePort(model, link, outside, localDirection);
    group.name = 'robot-charging-effect';
    group.visible = false;
    _metal.opacity = 0;
    _green.opacity = 0;
    _createCable();
    connector.name = 'magnetic-charging-connector';
    // Flat rectangular magnetic plug, aligned with the existing contact array.
    final body = three.Mesh(three.BoxGeometry(0.017, 0.030, 0.016), _metal)
      ..position.z = 0.007;
    connector.add(body);
    connector.add(
      three.Mesh(three.BoxGeometry(0.002, 0.026, 0.0015), _green)
        ..position.x = 0.005
        ..position.z = 0.0155,
    );
    group.add(connector);
    _dock.add(three.Mesh(three.BoxGeometry(0.018, 0.031, 0.001), _green));
    group.add(_dock);
  }

  static const segments = 48, sides = 8;
  final group = three.Group();
  final connector = three.Group();
  final _dock = three.Group();
  late final String link;
  late final vm.Vector3 localPort, localDirection;
  final port = vm.Vector3.zero(), direction = vm.Vector3(-1, 0, 0);
  final _up = vm.Vector3(0, 0, 1);
  final cableEnd = vm.Vector3.zero();
  final geometry = three.BufferGeometry();
  late final three.Float32BufferAttribute _positions, _normals;
  final _metal = three.MeshStandardMaterial.fromMap({
    'color': 0x596269,
    'metalness': 0.8,
    'roughness': 0.28,
    'transparent': true,
  });
  final _green = three.MeshBasicMaterial.fromMap({
    'color': 0x53ff98,
    'transparent': true,
    'depthWrite': false,
    'blending': three.AdditiveBlending,
  });
  late final three.ShaderMaterial cableMaterial, glowMaterial;
  bool active = false, _disposed = false;
  double strength = 0, reveal = 0, _time = 0, _snap = 0;

  double get flowTime => _time;
  // Same phase as the cable shader at vProgress=0 (the robot connector).
  double get arrivalPulse {
    final phase = (_time * 0.7) % 1.0;
    return math.exp(-math.pow((phase - 0.5) * 14, 2));
  }

  static vm.Vector3 _surfacePort(
    UrdfModel model,
    String link,
    vm.Vector3 outside,
    vm.Vector3 outward,
  ) {
    var nearest = double.infinity;
    final a = three.Vector3(), b = three.Vector3(), c = three.Vector3();
    final hit = three.Vector3();
    for (final visual in model.visuals[link] ?? <UrdfVisual>[]) {
      final mesh = model.meshes[visual.mesh];
      if (mesh == null) continue;
      final inverse = vm.Matrix4.copy(visual.origin)..invert();
      final origin = inverse.transform3(outside.clone());
      final inward = inverse.getRotation().transformed(-outward);
      final ray = three.Ray.originDirection(
        three.Vector3(origin.x, origin.y, origin.z),
        three.Vector3(inward.x, inward.y, inward.z),
      );
      final data = mesh.data;
      for (var i = 0; i < data.length; i += 12) {
        a.setValues(data[i], data[i + 1], data[i + 2]);
        b.setValues(data[i + 3], data[i + 4], data[i + 5]);
        c.setValues(data[i + 6], data[i + 7], data[i + 8]);
        if (ray.intersectTriangle(a, b, c, false, hit) != null) {
          nearest = math.min(nearest, hit.distanceTo(ray.origin));
        }
      }
    }
    // Embed the contact face by 1 mm to avoid a visible gap at the actual skin.
    return nearest.isFinite ? outside - outward * (nearest + 0.001) : outside;
  }

  void _createCable() {
    const count = (segments + 1) * (sides + 1);
    _positions = three.Float32BufferAttribute(Float32List(count * 3), 3)
      ..setUsage(three.DynamicDrawUsage);
    _normals = three.Float32BufferAttribute(Float32List(count * 3), 3)
      ..setUsage(three.DynamicDrawUsage);
    final uv = Float32List(count * 2);
    final indices = <int>[];
    for (var i = 0; i <= segments; i++) {
      for (var j = 0; j <= sides; j++) {
        final index = i * (sides + 1) + j;
        uv[index * 2] = i / segments;
        uv[index * 2 + 1] = j / sides;
        if (i < segments && j < sides) {
          final a = index, b = index + sides + 1;
          indices.addAll([a, a + 1, b, b, a + 1, b + 1]);
        }
      }
    }
    geometry.setIndex(indices);
    geometry.setAttributeFromString('position', _positions);
    geometry.setAttributeFromString('normal', _normals);
    geometry.setAttributeFromString('uv', three.Float32BufferAttribute(uv, 2));
    three.ShaderMaterial material(bool glow) => three.ShaderMaterial.fromMap({
      'uniforms': {
        'uTime': {'value': 0.0},
        'uStrength': {'value': 0.0},
        'uReveal': {'value': 0.0},
        'uGlow': {'value': glow ? 1.0 : 0.0},
      },
      'vertexShader': _vertexShader,
      'fragmentShader': _fragmentShader,
      'transparent': true,
      'depthWrite': !glow,
      'blending': glow ? three.AdditiveBlending : three.NormalBlending,
    });
    cableMaterial = material(false);
    glowMaterial = material(true);
    group.add(
      three.Mesh(geometry, cableMaterial)
        ..name = 'charging-cable'
        ..frustumCulled = false,
    );
    group.add(
      three.Mesh(geometry, glowMaterial)
        ..name = 'charging-cable-glow'
        ..frustumCulled = false,
    );
  }

  void setCharging(bool value) {
    if (_disposed || active == value) return;
    active = value;
    if (value) {
      if (strength < 0.005) {
        reveal = 0;
        _snap = 0.09;
      }
      group.visible = true;
      _updateShape();
    }
  }

  void updateAnchor(vm.Matrix4 world) {
    if (_disposed) return;
    port.setFrom(world.transform3(localPort.clone()));
    direction
      ..setFrom(world.getRotation().transformed(localDirection))
      ..normalize();
    _up.setFrom(world.getRotation().transformed(vm.Vector3(0, 0, 1)));
    if (group.visible) _updateShape();
  }

  void animate(double dt, {bool reducedMotion = false}) {
    if (_disposed || !group.visible) return;
    final step = dt.clamp(0.0, 0.1);
    final target = active ? 1.0 : 0.0;
    strength +=
        (target - strength) *
        (reducedMotion ? 1.0 : 1 - math.exp(-step * (active ? 9 : 6)));
    if (active)
      reveal = reducedMotion ? 1.1 : math.min(1.1, reveal + step * 1.3);
    if (!reducedMotion) _time += step;
    final gap = 1 - (reveal / 0.4).clamp(0.0, 1.0);
    final nextSnap = active ? 0.09 * gap * gap * gap : 0.0;
    if (_snap != nextSnap) {
      _snap = nextSnap;
      _updateShape();
    }
    for (final material in [cableMaterial, glowMaterial]) {
      material.uniforms['uTime']['value'] = _time;
      material.uniforms['uStrength']['value'] = strength;
      material.uniforms['uReveal']['value'] = reveal;
    }
    _metal.opacity = strength;
    _green.opacity =
        strength * (reducedMotion ? 0.65 : 0.5 + 0.5 * arrivalPulse);
    if (!active && strength < 0.005) {
      group.visible = false;
      strength = 0;
    }
  }

  void _updateShape() {
    final vertical = _up - direction * _up.dot(direction)
      ..normalize();
    final across = direction.cross(vertical)..normalize();
    final basis = three.Matrix4().makeBasis(
      three.Vector3(vertical.x, vertical.y, vertical.z),
      three.Vector3(across.x, across.y, across.z),
      three.Vector3(direction.x, direction.y, direction.z),
    );
    final quaternion = three.Quaternion().setFromRotationMatrix(basis);
    final plug = port + direction * _snap;
    connector.position.setValues(plug.x, plug.y, plug.z);
    connector.quaternion.setFrom(quaternion);
    _dock.position.setValues(port.x, port.y, port.z);
    _dock.quaternion.setFrom(quaternion);
    final horizontal = vm.Vector3(direction.x, direction.y, 0);
    if (horizontal.length < 0.1) horizontal.setValues(-1, 0, 0);
    horizontal.normalize();
    final sideways = vm.Vector3(-horizontal.y, horizontal.x, 0);
    // Cable leaves the lower edge rather than projecting out from the face.
    final p0 = plug - vertical * 0.009 + direction * 0.008;
    final mid = port + horizontal * 0.24
      ..z = (p0.z * 0.32).clamp(0.03, 0.20);
    final bend = math.min(0.15, mid.z - 0.009);
    final p1 = p0 + direction * 0.055 + sideways * 0.055
      ..z = math.max(p0.z - 0.12, mid.z + 0.04);
    final p2 = mid - horizontal * 0.06 + sideways * 0.04
      ..z = mid.z + bend;
    final q1 = mid + horizontal * 0.06 - sideways * 0.04
      ..z = mid.z - bend;
    cableEnd
      ..setFrom(port + horizontal * 0.65 + sideways * 0.03)
      ..z = 0.007;
    final q2 = cableEnd - horizontal * 0.20 - sideways * 0.06;
    vm.Vector3? previousNormal;
    for (var i = 0; i <= segments; i++) {
      final phase = i / segments * 2;
      final t = phase <= 1 ? phase : phase - 1, u = 1 - t;
      final a = phase <= 1 ? p0 : mid, b = phase <= 1 ? p1 : q1;
      final c = phase <= 1 ? p2 : q2, d = phase <= 1 ? mid : cableEnd;
      final center =
          a * (u * u * u) +
          b * (3 * u * u * t) +
          c * (3 * u * t * t) +
          d * (t * t * t);
      final tangent =
          (b - a) * (3 * u * u) + (c - b) * (6 * u * t) + (d - c) * (3 * t * t);
      tangent.normalize();
      final reference = tangent.z.abs() > 0.9
          ? vm.Vector3(1, 0, 0)
          : vm.Vector3(0, 0, 1);
      final n = previousNormal == null
          ? tangent.cross(reference)
          : previousNormal - tangent * previousNormal.dot(tangent);
      n.normalize();
      previousNormal = n;
      final binormal = tangent.cross(n)..normalize();
      for (var j = 0; j <= sides; j++) {
        final angle = j / sides * math.pi * 2;
        final normal = n * math.cos(angle) + binormal * math.sin(angle);
        final point = center + normal * 0.0035;
        final index = i * (sides + 1) + j;
        _positions.setXYZ(index, point.x, point.y, point.z);
        _normals.setXYZ(index, normal.x, normal.y, normal.z);
      }
    }
    _positions.needsUpdate = true;
    _normals.needsUpdate = true;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    group.dispose();
  }
}

const _vertexShader = r'''
uniform float uGlow;
varying float vProgress;
varying vec3 vNormal;
void main() {
  vProgress = uv.x;
  vNormal = normalize(normalMatrix * normal);
  gl_Position = projectionMatrix * modelViewMatrix * vec4(position + normal * uGlow * 0.0025, 1.0);
}
''';

const _fragmentShader = r'''
uniform float uTime;
uniform float uStrength;
uniform float uReveal;
uniform float uGlow;
varying float vProgress;
varying vec3 vNormal;
void main() {
  float fade = 1.0 - smoothstep(0.65, 1.0, vProgress);
  float revealed = 1.0 - smoothstep(uReveal - 0.06, uReveal, vProgress);
  float pulse = exp(-pow((fract(vProgress * 3.0 + uTime * 0.7) - 0.5) * 8.0, 2.0));
  float light = 0.65 + 0.35 * abs(dot(normalize(vNormal), normalize(vec3(0.4, 0.5, 1.0))));
  vec3 green = vec3(0.13, 1.0, 0.43);
  vec3 color = mix(vec3(0.12, 0.15, 0.16) * light + green * pulse * 0.9, green, uGlow);
  float alpha = uStrength * fade * revealed * mix(1.0, 0.12 + pulse * 0.35, uGlow);
  if (alpha < 0.003) discard;
  gl_FragColor = vec4(color, alpha);
}
''';
