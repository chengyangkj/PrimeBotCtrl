const robotAtmosphereVertexShader = '''
uniform float uDark;
uniform float uTime;
uniform float uPointScale;
varying float vOpacity;
varying float vDark;
varying vec3 vDust;
void main() {
  float speed = mix(0.072, 0.014, uDark);
  float phase = fract(position.z - uTime * speed);
  float drift = uTime * mix(0.10, 0.035, uDark);
  vec3 p = vec3(
      mod(position.x * 10.0 + drift, 10.0) - 5.0,
      position.y * 10.0 - 5.0,
      0.08 + phase * mix(4.2, 1.6, uDark));
  p.xy += vec2(sin(uTime * 0.5 + position.z * 70.0),
      cos(uTime * 0.3 + position.x * 90.0)) * mix(0.16, 0.09, uDark);
  vec4 view = modelViewMatrix * vec4(p, 1.0);
  gl_Position = projectionMatrix * view;
  float size = mix(0.055, 0.036, uDark) * (0.55 + position.z);
  gl_PointSize = clamp(size * uPointScale / max(-view.z, 0.2), mix(2.5, 2.4, uDark), mix(18.0, 12.0, uDark));
  float edgeFade = smoothstep(0.0, 0.10, phase) * (1.0 - smoothstep(0.85, 1.0, phase));
  float distanceFade = 1.0 - smoothstep(2.5, 6.0, length(view.xyz));
  vOpacity = edgeFade * distanceFade * mix(0.90, 0.62, uDark);
  vDark = uDark;
  vDust = vec3(position.x * 91.7 + position.z * 37.1,
      0.72 + position.y * 0.56, position.z * 6.2831853 + uTime * 0.09);
}
''';

const robotAtmosphereFragmentShader = '''
varying float vOpacity;
varying float vDark;
varying vec3 vDust;
float branch(vec2 arm, float start, float end) {
  float distance = abs(abs(arm.y) - (arm.x - start) * 0.72);
  float line = 1.0 - smoothstep(0.026, 0.063, distance);
  return line * smoothstep(start - 0.015, start + 0.025, arm.x)
      * (1.0 - smoothstep(end - 0.04, end, arm.x));
}
void main() {
  vec2 q = (gl_PointCoord - vec2(0.5)) * 2.0;
  float r = length(q);
  float angle = atan(q.y, q.x);
  // Six main arms, each with two pairs of smaller branches.
  float folded = mod(angle + 0.5235988, 1.0471976) - 0.5235988;
  vec2 arm = r * vec2(cos(folded), sin(folded));
  float stem = (1.0 - smoothstep(0.032, 0.075, abs(arm.y)))
      * (1.0 - smoothstep(0.88, 1.0, arm.x));
  float snowShape = max(stem, max(branch(arm, 0.33, 0.60), branch(arm, 0.58, 0.85)));
  snowShape *= 1.0 - smoothstep(0.92, 1.0, r);
  float c = cos(vDust.z), s = sin(vDust.z);
  vec2 dustPoint = vec2(c * q.x - s * q.y, s * q.x + c * q.y);
  dustPoint.x *= vDust.y;
  float dustAngle = atan(dustPoint.y, dustPoint.x);
  float contour = 1.0 + 0.15 * sin(dustAngle * 2.0 + vDust.x)
      + 0.10 * sin(dustAngle * 3.0 + vDust.x * 1.7)
      + 0.06 * sin(dustAngle * 7.0 + vDust.x * 0.4);
  float dustRadius = length(dustPoint) * contour;
  float dustShape = 1.0 - smoothstep(0.38, 0.90, dustRadius);
  float alpha = mix(snowShape, dustShape, vDark) * vOpacity;
  vec3 snow = mix(vec3(0.98, 0.99, 1.0), vec3(0.64, 0.73, 0.84), r * 0.35);
  vec3 dust = vec3(0.68, 0.69, 0.72) * (0.90 + 0.14 * sin(vDust.x)
      + 0.08 * (1.0 - dustRadius));
  gl_FragColor = vec4(mix(snow, dust, vDark), alpha);
}
''';
