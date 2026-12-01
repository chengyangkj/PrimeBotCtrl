const robotSkyVertexShader = '''
varying vec3 vSkyDirection;
void main() {
  vSkyDirection = position;
  vec4 world = vec4(position + cameraPosition, 1.0);
  gl_Position = projectionMatrix * viewMatrix * world;
}
''';

const robotSkyFragmentShader = '''
uniform float uDark;
uniform float uTime;
varying vec3 vSkyDirection;
float hash(vec2 p) {
  return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0)), f.x), f.y);
}
float cloudNoise(vec2 p) {
  return noise(p) * 0.50 + noise(p * 2.03 + 7.1) * 0.25 +
         noise(p * 4.11 + 13.7) * 0.13 + noise(p * 8.23 + 21.3) * 0.08 +
         noise(p * 16.47 + 31.9) * 0.04;
}
void main() {
  vec3 direction = normalize(vSkyDirection);
  float elevation = max(direction.z, 0.0);
  vec3 horizon = mix(vec3(0.85, 0.92, 0.97), vec3(0.12, 0.21, 0.29), uDark);
  vec3 zenith = mix(vec3(0.39, 0.62, 0.80), vec3(0.01, 0.025, 0.055), uDark);
  vec3 color = mix(horizon, zenith, smoothstep(0.0, 0.75, elevation));
  // Project a soft cloud layer above the horizon; it follows the viewing direction.
  vec2 p = direction.xy / (elevation + 0.18) * 1.5;
  p += vec2(uTime * 0.008, uTime * 0.003);
  float density = cloudNoise(p);
  float edgeAA = max(fwidth(density), 0.003);
  float cloud = smoothstep(0.49 - edgeAA, 0.62 + edgeAA, density);
  cloud *= smoothstep(0.0, 0.055, direction.z);
  float lighting = smoothstep(0.49, 0.72, density);
  vec3 shadow = mix(vec3(0.65, 0.77, 0.85), vec3(0.10, 0.16, 0.23), uDark);
  vec3 highlight = mix(vec3(0.98, 0.99, 1.0), vec3(0.25, 0.33, 0.42), uDark);
  color = mix(color, mix(shadow, highlight, lighting), cloud * 0.85);
  gl_FragColor = vec4(color, 1.0);
}
''';
