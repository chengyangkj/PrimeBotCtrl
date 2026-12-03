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
uniform float uHorizonBias;
uniform sampler2D uSnowPanorama;
uniform float uHasSnowPanorama;
uniform sampler2D uMoonPanorama;
uniform float uHasMoonPanorama;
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
  return noise(p) * 0.58 + noise(p * 2.03 + 7.1) * 0.27 + noise(p * 4.11 + 13.7) * 0.15;
}
float ridge(float azimuth, float seed) {
  float x = azimuth * 24.0;
  float cell = floor(x), f = fract(x);
  float a = hash(vec2(mod(cell, 24.0), seed));
  float b = hash(vec2(mod(cell + 1.0, 24.0), seed));
  return 0.026 + mix(a, b, f) * 0.105 + noise(vec2(azimuth * 85.0, seed)) * 0.008;
}
vec3 panoramaColor(sampler2D panorama, vec2 uv, vec3 direction, float repeats) {
  // Continuous angular derivatives avoid mip-level stripes at the atan seam.
  vec3 dx = dFdx(direction), dy = dFdy(direction);
  float scale = repeats / max(dot(direction.xy, direction.xy) * 6.2831853, 0.001);
  float duDx = (direction.x * dx.y - direction.y * dx.x) * scale;
  float duDy = (direction.x * dy.y - direction.y * dy.x) * scale;
  return textureGrad(panorama, uv,
      vec2(duDx, dFdx(uv.y)), vec2(duDy, dFdy(uv.y))).rgb;
}
void main() {
  vec3 direction = normalize(vSkyDirection);
  // The stylized skyline meets the close fog edge at the normal viewing pitch.
  float elevation = direction.z + uHorizonBias;
  float angle = atan(direction.y, direction.x);
  float azimuth = angle / 6.2831853 + 0.5;
  vec3 horizon = mix(vec3(0.88, 0.92, 0.96), vec3(0.558, 0.556, 0.552), uDark);
  vec3 zenith = mix(vec3(0.62, 0.77, 0.90), vec3(0.012, 0.016, 0.025), uDark);
  vec3 color = mix(horizon, zenith, smoothstep(0.0, mix(0.65, 0.25, uDark), max(elevation, 0.0)));
  float glow = exp(-pow(elevation / 0.065, 2.0));
  color += vec3(0.035, 0.040, 0.045) * glow * uDark;
  float clouds = cloudNoise(vec2(azimuth * 8.0 + uTime * 0.002, elevation * 3.0));
  float cloud = smoothstep(0.52, 0.74, clouds) * smoothstep(0.10, 0.30, elevation);
  color = mix(color, mix(vec3(0.96, 0.97, 0.98), vec3(0.16, 0.19, 0.25), uDark), cloud * 0.32 * (1.0 - uDark));
  // Layered angular ridges flank the forward/back view, leaving a clearer center.
  float flank = mix(0.20, 1.0, smoothstep(0.06, 0.42, abs(sin(angle))));
  float farRidge = ridge(azimuth, 3.7) * 0.75 * flank;
  float nearRidge = ridge(azimuth, 11.2) * flank;
  float aa = max(fwidth(elevation), 0.0006);
  float baseFog = smoothstep(-0.012, 0.025, elevation);
  float farMask = (1.0 - smoothstep(farRidge - aa, farRidge + aa, elevation)) * baseFog;
  color = mix(color, vec3(0.70, 0.79, 0.86), farMask * 0.65 * (1.0 - uDark) * (1.0 - uHasSnowPanorama));
  float nearMask = (1.0 - smoothstep(nearRidge - aa, nearRidge + aa, elevation)) * baseFog;
  float height = elevation / max(nearRidge, 0.005);
  float facet = smoothstep(0.0, 1.0, fract(azimuth * 24.0));
  vec3 rock = mix(vec3(0.51, 0.63, 0.73), vec3(0.68, 0.77, 0.83), facet);
  float snow = smoothstep(0.42, 0.70, height + noise(vec2(azimuth * 180.0, elevation * 75.0)) * 0.13);
  vec3 snowColor = mix(vec3(0.77, 0.86, 0.92), vec3(0.97, 0.985, 1.0), facet);
  color = mix(color, mix(rock, snowColor, snow), nearMask * 0.94 * (1.0 - uDark) * (1.0 - uHasSnowPanorama));
  if (uDark > 0.5 && uHasMoonPanorama < 0.5) {
    vec2 compass = vec2(cos(angle), sin(angle));
    float hills = 0.035 + noise(compass * 6.0 + 2.7) * 0.10
        + noise(compass * 14.0 + 6.2) * 0.025;
    float distantHills = hills * 0.72 + 0.018;
    float distantMask = 1.0 - smoothstep(distantHills - aa, distantHills + aa, elevation);
    color = mix(color, vec3(0.24, 0.26, 0.29), distantMask);
    float hillMask = 1.0 - smoothstep(hills - aa, hills + aa, elevation);
    float rockDetail = cloudNoise(compass * 55.0 + elevation * vec2(21.0, 95.0));
    vec3 moonRock = mix(vec3(0.27, 0.29, 0.32), vec3(0.44, 0.45, 0.47), rockDetail);
    float ridgeLight = exp(-pow((elevation - hills) / 0.006, 2.0));
    moonRock += ridgeLight * 0.09;
    moonRock = mix(horizon, moonRock, smoothstep(-0.005, 0.065, elevation));
    color = mix(color, moonRock, hillMask);
  }
  if (uHasSnowPanorama > 0.5 && uDark < 0.5) {
    // The cropped mountain strip is mirrored to join across front and rear views.
    vec2 uv = vec2(azimuth * 2.0 + 0.5, clamp((0.50 - elevation * 0.55 - 0.29) / 0.21, 0.0, 1.0));
    vec3 photo = panoramaColor(uSnowPanorama, uv, direction, 2.0);
    float lowerFog = smoothstep(0.0, 0.045, elevation);
    float upperFog = 1.0 - smoothstep(0.20, 0.30, elevation);
    color = mix(color, mix(horizon, photo, 0.85), lowerFog * upperFog);
  }
  if (uDark > 0.5 && uHasMoonPanorama > 0.5) {
    vec2 uv = vec2(azimuth, clamp(1.0 - elevation * 4.0, 0.0, 1.0));
    vec3 photo = panoramaColor(uMoonPanorama, uv, direction, 1.0) * 0.82;
    color = mix(horizon, photo, smoothstep(0.0, 0.055, elevation));
  }
  gl_FragColor = vec4(color, 1.0);
}
''';
