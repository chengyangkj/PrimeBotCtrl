// Water plane: moving surface coordinates and contact-sized ripple history.
const robotGroundVertexShader = '''
varying vec2 vGround;
void main() {
  vec4 world = modelMatrix * vec4(position, 1.0);
  vGround = world.xy;
  gl_Position = projectionMatrix * viewMatrix * world;
}
''';

const robotGroundFragmentShader = '''
uniform float uTime;
uniform float uRadius;
uniform float uDark;
uniform vec2 uRobot;
uniform vec2 uFootprint;
uniform vec2 uTravel;
uniform vec4 uRipples[16];
uniform vec4 uLife[16];
varying vec2 vGround;
void main() {
  vec2 world = vGround + uTravel;
  vec2 p = world / uRadius;
  float distanceFade = exp(-length(vGround) / (uRadius * 14.0));
  vec3 horizon = mix(vec3(0.37, 0.64, 0.71), vec3(0.05, 0.13, 0.18), uDark);
  vec3 water = mix(vec3(0.20, 0.48, 0.57), vec3(0.025, 0.105, 0.15), uDark);
  // Pulse brightness in place; directional surface motion comes only from travel.
  float shimmer = sin(p.x * 5.0 + sin(p.y * 3.2)) *
                  cos(p.y * 6.5 + sin(p.x * 2.3)) *
                  (0.85 + 0.15 * sin(uTime * 0.35));
  vec3 color = mix(horizon, water + vec3(0.01, 0.025, 0.03) * shimmer, distanceFade);
  vec2 cell = fract(p * 7.0 + 0.5) - 0.5;
  float d = length(cell);
  float aa = max(fwidth(d), 0.003);
  float dots = 1.0 - smoothstep(0.035 - aa, 0.035 + aa, d);
  vec3 cyan = mix(vec3(0.02, 0.25, 0.34), vec3(0.12, 0.67, 0.83), uDark);
  color += cyan * dots * 0.15 * distanceFade * (1.0 - smoothstep(0.08, 0.3, aa));
  float waveHeight = 0.0;
  vec2 waveSlope = vec2(0.0);
  for (int i = 0; i < 16; i++) {
    float age = uTime - uLife[i].x;
    if (uLife[i].y > 0.5 && age >= 0.0 && age < 3.0) {
      vec2 delta = world - uRipples[i].xy;
      vec2 size = max(uRipples[i].zw, vec2(0.035)) + vec2(age * 0.28);
      float k0 = length(delta / size);
      float k1 = length(delta / (size * size));
      // Approximate distance to the expanding contact outline in meters.
      float dist = k0 * (k0 - 1.0) / max(k1, 0.001);
      float spread = 0.07 + age * 0.045;
      float envelope = exp(-dist * dist / (2.0 * spread * spread));
      float fade = smoothstep(0.0, 0.15, age) * (1.0 - smoothstep(0.3, 3.0, age));
      float phase = dist * 42.0;
      float strength = envelope * fade * uLife[i].z / (1.0 + age * 1.3);
      // A soft wave packet has alternating crests/troughs, rather than luminous lines.
      waveHeight += sin(phase) * strength;
      vec2 direction = delta / (size * size);
      direction /= max(length(direction), 0.001);
      waveSlope += direction * cos(phase) * strength;
    }
  }
  vec3 normal = normalize(vec3(-waveSlope * 0.55, 1.0));
  vec3 light = normalize(vec3(-0.4, 0.6, 1.0));
  float reflection = pow(max(dot(normal, light), 0.0), 18.0);
  float flatReflection = pow(light.z, 18.0);
  vec3 reflectedSky = mix(vec3(0.65, 0.82, 0.88), vec3(0.32, 0.54, 0.64), uDark);
  color += reflectedSky * (reflection - flatReflection) * 0.95;
  color += vec3(0.035, 0.055, 0.065) * waveHeight;
  vec2 contact = (vGround - uRobot) / max(uFootprint, vec2(0.04));
  color *= 1.0 - exp(-dot(contact, contact) * 2.3) * mix(0.15, 0.4, uDark);
  gl_FragColor = vec4(color, 1.0);
}
''';
