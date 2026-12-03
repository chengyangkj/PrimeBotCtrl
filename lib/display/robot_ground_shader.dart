// Dashboard ground with local contact dents and recovering footsteps.
const robotGroundVertexShader = '''
uniform vec2 uTravel;
uniform vec4 uContacts[4];
uniform vec4 uTrail[16];
uniform float uTrailLife[16];
varying vec2 vGround;
varying vec3 vSurfaceNormal;
varying float vDent;
vec3 contactDent(vec2 p, vec4 contact) {
  if (contact.z <= 0.0 || contact.w <= 0.0) return vec3(0.0);
  vec2 q = (p - contact.xy) / contact.zw;
  float r = length(q);
  float t = clamp((r - 0.65) / 1.15, 0.0, 1.0);
  float height = 1.0 - t * t * (3.0 - 2.0 * t);
  vec2 gradient = -6.0 * t * (1.0 - t) / 1.15 * q / max(r, 0.001) / contact.zw;
  return vec3(height, gradient);
}
void main() {
  vec4 world = modelMatrix * vec4(position, 1.0);
  vGround = world.xy;
  vec3 dent = vec3(0.0);
  for (int i = 0; i < 4; i++) {
    vec3 candidate = contactDent(world.xy, uContacts[i]);
    if (candidate.x > dent.x) dent = candidate;
  }
  for (int i = 0; i < 16; i++) {
    vec3 candidate = contactDent(world.xy + uTravel, uTrail[i]) * uTrailLife[i];
    if (candidate.x > dent.x) dent = candidate;
  }
  // The contact plateau stays at the model's measured support height.
  world.z += 0.032 * (1.0 - dent.x);
  vDent = dent.x;
  vSurfaceNormal = vec3(dent.yz * 0.032, 1.0);
  gl_Position = projectionMatrix * viewMatrix * world;
}
''';
const robotGroundFragmentShader = '''
uniform float uDark;
uniform vec2 uTravel;
uniform vec2 uRobot;
uniform vec2 uFootprint;
uniform sampler2D uMoonSoil;
uniform float uHasMoonSoil;
uniform sampler2D uSnowSoil;
uniform float uHasSnowSoil;
uniform sampler2D uSnowNormal;
uniform float uHasSnowNormal;
varying vec2 vGround;
varying vec3 vSurfaceNormal;
varying float vDent;
float grain(vec2 p) {
  return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float lunarCrater(vec2 p) {
  vec2 cell = floor(p / 1.4);
  float shade = 0.0;
  for (int x = -1; x <= 1; x++) {
    for (int y = -1; y <= 1; y++) {
      vec2 id = cell + vec2(float(x), float(y));
      vec2 center = (id + vec2(0.25 + grain(id) * 0.5,
          0.25 + grain(id + 19.0) * 0.5)) * 1.4;
      float radius = 0.12 + grain(id + 7.0) * 0.30;
      vec2 q = (p - center) / radius;
      float r = length(q);
      float bowl = exp(-r * r * 2.5);
      float rim = exp(-pow((r - 1.0) * 5.0, 2.0));
      shade += -bowl * 0.042 + rim * 0.026 - q.y * rim * 0.018;
    }
  }
  return shade;
}
void main() {
  vec2 world = vGround + uTravel;
  float fog = smoothstep(3.0, 11.5, length(vGround));
  vec3 nearColor = mix(vec3(0.92, 0.945, 0.97), vec3(0.29, 0.30, 0.33), uDark);
  vec3 horizon = mix(vec3(0.88, 0.92, 0.96), vec3(0.558, 0.556, 0.552), uDark);
  vec3 color = mix(nearColor, horizon, fog);
  float detail = 1.0 - smoothstep(0.2, 1.0, max(fwidth(world.x), fwidth(world.y)) * 28.0);
  color += (grain(floor(world * 28.0)) - 0.5) * mix(0.004, 0.009, uDark) * detail * (1.0 - fog);
  if (uDark > 0.5 && uHasMoonSoil > 0.5) {
    vec3 soil = texture2D(uMoonSoil, world * 0.42).rgb * 0.82;
    color = mix(soil, horizon, fog);
  } else if (uDark < 0.5 && uHasSnowSoil > 0.5) {
    vec3 snow = texture2D(uSnowSoil, world * 0.75).rgb;
    snow = mix(snow, vec3(0.985, 0.992, 1.0), 0.82);
    color = mix(snow, horizon, fog);
  } else {
    color += lunarCrater(world) * uDark * (1.0 - fog);
  }
  float snowDrift = sin(world.x * 1.8 + sin(world.y * 1.4)) * sin(world.y * 2.3) * 0.006;
  color += snowDrift * (1.0 - uDark) * (1.0 - uHasSnowSoil) * (1.0 - fog);
  vec3 surfaceNormal = vSurfaceNormal;
  if (uDark < 0.5 && uHasSnowNormal > 0.5) {
    vec3 snowNormal = texture2D(uSnowNormal, world * 0.75).rgb * 2.0 - 1.0;
    surfaceNormal.xy += snowNormal.xy * 0.38;
    surfaceNormal.z *= max(snowNormal.z, 0.35);
  }
  vec3 normal = normalize(surfaceNormal);
  float slopeLight = dot(normal.xy, normalize(vec2(-0.5, -0.8)));
  color *= 1.0 + (slopeLight * 0.40 - vDent * 0.07) * (1.0 - fog);
  vec2 shadow = (vGround - uRobot) / max(uFootprint, vec2(0.06));
  color *= 1.0 - exp(-dot(shadow, shadow) * 1.8) * mix(0.12, 0.24, uDark) * (1.0 - fog);
  float edgeFog = smoothstep(7.0, 12.0, length(vGround));
  color = mix(color, horizon, edgeFog);
  gl_FragColor = vec4(color, 1.0 - edgeFog);
}
''';
