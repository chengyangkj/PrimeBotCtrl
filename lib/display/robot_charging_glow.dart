import 'dart:math' as math;
import 'package:three_js/three_js.dart' as three;
import 'package:vector_math/vector_math_64.dart' as vm;

/// Transparent charge-level shell; shares the model's existing GPU geometry.
class RobotChargingGlow {
  final meshes = <three.Mesh>[];
  final material = three.ShaderMaterial.fromMap({
    'uniforms': {
      'uLevel': {'value': 0.0},
      'uStrength': {'value': 0.0},
      'uMinHeight': {'value': 0.0},
      'uMaxHeight': {'value': 1.0},
      'uTime': {'value': 0.0},
      'uArrival': {'value': 0.0},
      'uFlow': {'value': 0.0},
    },
    'vertexShader': _vertex,
    'fragmentShader': _fragment,
    'transparent': true,
    'depthWrite': false,
  });
  bool active = false, _flowActive = false;
  double level = 0, targetLevel = 0, _strength = 0, _time = 0;

  void addTo(
    three.Group link,
    three.BufferGeometry geometry,
    vm.Matrix4 origin,
  ) {
    final mesh = three.Mesh(geometry, material)
      ..name = 'charging-body-glow'
      ..visible = false
      ..matrixAutoUpdate = false;
    mesh.matrix.storage.setAll(0, origin.storage);
    link.add(mesh);
    meshes.add(mesh);
  }

  void setCharge({
    required bool enabled,
    required double percentage,
    required bool flowActive,
  }) {
    active = enabled;
    _flowActive = flowActive;
    material.uniforms['uFlow']['value'] = flowActive ? 1.0 : 0.0;
    targetLevel = percentage.isFinite ? (percentage / 100).clamp(0.0, 1.0) : 0;
    if (enabled) {
      for (final mesh in meshes) {
        mesh.visible = true;
      }
    }
  }

  void setHeightBounds(double min, double max) {
    material.uniforms['uMinHeight']['value'] = min;
    material.uniforms['uMaxHeight']['value'] = math.max(max, min + 0.001);
  }

  void animate(
    double dt, {
    bool reducedMotion = false,
    required double flowTime,
    required double arrivalPulse,
  }) {
    if (!active && _strength == 0) return;
    final step = dt.clamp(0.0, 0.1);
    final blend = reducedMotion ? 1.0 : 1 - math.exp(-step * 6);
    level += (targetLevel - level) * blend;
    _strength += ((active ? 1.0 : 0.0) - _strength) * blend;
    if (!reducedMotion) _time += step;
    material.uniforms['uLevel']['value'] = level;
    material.uniforms['uStrength']['value'] = _strength;
    material.uniforms['uTime']['value'] = _flowActive ? flowTime : _time;
    material.uniforms['uArrival']['value'] = reducedMotion || !_flowActive
        ? 0.0
        : arrivalPulse;
    if (!active && _strength < 0.005) {
      _strength = 0;
      for (final mesh in meshes) {
        mesh.visible = false;
      }
    }
  }
}

const _vertex = r'''
varying float vHeight;
varying vec3 vNormal;
varying vec3 vView;
void main() {
  vec3 shell = position + normal * 0.0015;
  vHeight = (modelMatrix * vec4(position, 1.0)).z;
  vec4 view = modelViewMatrix * vec4(shell, 1.0);
  vView = -view.xyz;
  vNormal = normalize(normalMatrix * normal);
  gl_Position = projectionMatrix * view;
}
''';

const _fragment = r'''
uniform float uLevel;
uniform float uStrength;
uniform float uMinHeight;
uniform float uMaxHeight;
uniform float uTime;
uniform float uArrival;
uniform float uFlow;
varying float vHeight;
varying vec3 vNormal;
varying vec3 vView;
void main() {
  float height = clamp((vHeight - uMinHeight) / (uMaxHeight - uMinHeight), 0.0, 1.0);
  float fill = uLevel >= 0.999 ? 1.0 : 1.0 - smoothstep(uLevel - 0.008, uLevel + 0.008, height);
  if (uLevel < 0.001 || fill < 0.001) discard;
  float rim = pow(1.0 - abs(dot(normalize(vNormal), normalize(vView))), 2.0);
  float edge = exp(-pow((height - uLevel) * 55.0, 2.0));
  // Each arriving cable pulse softly flashes the filled area and starts a wave.
  float wave = exp(-pow((height - fract(uTime * 0.7 + 0.5) * uLevel) * 55.0, 2.0)) * uFlow;
  float pulse = 0.95 + 0.05 * sin(uTime * 2.5);
  float alpha = uStrength * fill * (0.065 * pulse + rim * 0.07 + edge * 0.045 + uArrival * 0.06 + wave * 0.045);
  gl_FragColor = vec4(vec3(0.24, 1.0, 0.46), alpha);
}
''';
