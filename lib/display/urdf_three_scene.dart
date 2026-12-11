import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:three_js/three_js.dart' as three;
import 'package:vector_math/vector_math_64.dart' as vm;
import 'package:ros_flutter_gui_app/basic/urdf_model.dart';
import 'package:ros_flutter_gui_app/basic/robot_colors.dart';
import 'package:ros_flutter_gui_app/basic/body_posture.dart';
import 'package:ros_flutter_gui_app/basic/surface_motion.dart';
import 'robot_ground_shader.dart';
import 'robot_sky_shader.dart';
import 'robot_atmosphere_shader.dart';
import 'robot_surface.dart';
import 'robot_charging_effect.dart';
import 'robot_charging_glow.dart';
import '../basic/battery_telemetry.dart';

/// GPU geometry is immutable. Telemetry changes only link matrices and uniforms.
class UrdfThreeScene {
  UrdfThreeScene(this.model) {
    final bounds = model.bounds();
    radius = bounds.radius;
    center = bounds.center - vm.Vector3(0, 0, bounds.min.z + radius * 0.2);
    camera.up.setValues(0, 0, 1);
    scene.add(robot);
    final parts = RobotColorPart.forModel(model);
    for (final entry in model.visuals.entries) {
      final link = three.Group()..matrixAutoUpdate = false;
      links[entry.key] = link;
      robot.add(link);
      for (var i = 0; i < entry.value.length; i++) {
        final visual = entry.value[i];
        final part = parts.firstWhere(
          (p) => p.key == '${model.name}/${entry.key}/$i',
        );
        final mesh = model.meshes[visual.mesh];
        if (mesh == null) continue;
        final geometry = _geometries.putIfAbsent(
          visual.mesh,
          () => _geometry(mesh),
        );
        final material = _materials.putIfAbsent(
          visual.color,
          () => _material(visual.color),
        );
        _colorParts[part.key] = part;
        final object = three.Mesh(geometry, material)..matrixAutoUpdate = false;
        _coloredMeshes[part.key] = object;
        object.matrix.storage.setAll(0, visual.origin.storage);
        link.add(object);
        chargingGlow.addTo(link, geometry, visual.origin);
      }
    }
    charging = RobotChargingEffect(model);
    scene.add(charging.group);
    floorMaterial = three.ShaderMaterial.fromMap({
      'uniforms': <String, dynamic>{
        'uDark': {'value': 1.0},
        'uRobot': {'value': three.Vector2()},
        'uFootprint': {'value': three.Vector2(0.4, 0.4)},
        'uMoonSoil': <String, dynamic>{'value': null},
        'uHasMoonSoil': {'value': 0.0},
        'uSnowSoil': <String, dynamic>{'value': null},
        'uHasSnowSoil': {'value': 0.0},
        'uSnowNormal': <String, dynamic>{'value': null},
        'uHasSnowNormal': {'value': 0.0},
      },
      'vertexShader': robotGroundVertexShader,
      'fragmentShader': robotGroundFragmentShader,
      'transparent': true,
      'depthWrite': false,
    });
    surface = RobotSurface(floorMaterial);
    floor = three.Mesh(_groundGeometry(), floorMaterial)..name = 'robot-ground';
    skyMaterial = three.ShaderMaterial.fromMap({
      'uniforms': <String, dynamic>{
        'uDark': {'value': 1.0},
        'uTime': {'value': 0.0},
        'uHorizonBias': {'value': 0.035},
        'uSnowPanorama': <String, dynamic>{'value': null},
        'uHasSnowPanorama': {'value': 0.0},
        'uMoonPanorama': <String, dynamic>{'value': null},
        'uHasMoonPanorama': {'value': 0.0},
      },
      'vertexShader': robotSkyVertexShader,
      'fragmentShader': robotSkyFragmentShader,
      'side': three.BackSide,
      'depthWrite': false,
    });
    scene.add(
      three.Mesh(three.SphereGeometry(120, 24, 12), skyMaterial)
        ..name = 'robot-sky'
        ..frustumCulled = false,
    );
    atmosphereMaterial = three.ShaderMaterial.fromMap({
      'uniforms': <String, dynamic>{
        'uDark': {'value': 1.0},
        'uTime': {'value': 0.0},
        'uPointScale': {'value': 600.0},
      },
      'vertexShader': robotAtmosphereVertexShader,
      'fragmentShader': robotAtmosphereFragmentShader,
      'transparent': true,
      'depthWrite': false,
    });
    final random = math.Random(52);
    final particles = Float32List(420 * 3);
    for (var i = 0; i < particles.length; i++) {
      particles[i] = random.nextDouble();
    }
    final atmosphereGeometry = three.BufferGeometry()
      ..setAttributeFromString(
        'position',
        three.Float32BufferAttribute(particles, 3),
      );
    scene.add(
      three.Points(atmosphereGeometry, atmosphereMaterial)
        ..name = 'robot-atmosphere'
        ..frustumCulled = false,
    );
    scene.add(floor);
    scene.add(three.HemisphereLight(0xe7f6ff, 0x183543, 0.65));
    final key = three.DirectionalLight(0xffffff, 0.95)
      ..position.setValues(2, -3, 5);
    final rim = three.DirectionalLight(0x66dce9, 0.55)
      ..position.setValues(-3, 2, 2);
    scene.add(key);
    scene.add(rim);
    _cloudAttribute = three.Float32BufferAttribute(Float32List(2000 * 3), 3)
      ..setUsage(three.DynamicDrawUsage);
    final cloudGeometry = three.BufferGeometry()
      ..setAttributeFromString('position', _cloudAttribute)
      ..setDrawRange(0, 0);
    pointCloud = three.Points(
      cloudGeometry,
      three.PointsMaterial.fromMap({
        'color': 0x69dbe5,
        'size': 0.025,
        'sizeAttenuation': true,
      }),
    )..frustumCulled = false;
    scene.add(pointCloud);
    updatePose(const {});
    updateCamera();
  }

  final UrdfModel model;
  final scene = three.Scene();
  final camera = three.PerspectiveCamera(42, 1, 0.01, 250);
  final robot = three.Group();
  final chargingGlow = RobotChargingGlow();
  bool _chargingSession = false;
  final links = <String, three.Group>{};
  final _geometries = <String, three.BufferGeometry>{};
  final _materials = <int, three.Material>{};
  Map<int, three.Material> _tintedMaterials = {};
  final _coloredMeshes = <String, three.Mesh>{};
  final _colorParts = <String, RobotColorPart>{};
  RobotColors? _colors;

  void setColors(RobotColors colors) {
    if (_disposed || identical(_colors, colors)) return;
    _colors = colors;
    final next = <int, three.Material>{};
    for (final entry in _coloredMeshes.entries) {
      final part = _colorParts[entry.key]!;
      final argb = (part.visual.color & 0xff000000) | colors.colorFor(part);
      entry.value.material =
          _materials[argb] ??
          next.putIfAbsent(
            argb,
            () => _tintedMaterials[argb] ?? _material(argb),
          );
    }
    for (final entry in _tintedMaterials.entries) {
      if (!next.containsKey(entry.key)) entry.value.dispose();
    }
    _tintedMaterials = next;
  }

  static three.Material _material(int argb) =>
      three.MeshStandardMaterial.fromMap({
        'color': argb & 0xffffff,
        'metalness': 0.22,
        'roughness': 0.48,
        'opacity': ((argb >> 24) & 255) / 255,
        'transparent': ((argb >> 24) & 255) < 255,
      });

  late final three.Mesh floor;
  late final RobotChargingEffect charging;

  void updateBattery(BatteryTelemetry? battery) {
    if (_disposed) return;
    final chargingNow = battery?.chargeState == BatteryChargeState.charging;
    final full = battery?.chargeState == BatteryChargeState.full;
    final percentage = full ? 100.0 : battery?.percentage;
    final completed = _chargingSession &&
        battery?.chargeState == BatteryChargeState.idle &&
        (percentage ?? 0) >= 100;
    _chargingSession = chargingNow || full || completed;
    charging.setCharging(chargingNow);
    chargingGlow.setCharge(
      enabled: _chargingSession && percentage != null && percentage.isFinite,
      percentage: percentage ?? 0,
      flowActive: chargingNow,
    );
  }
  late final RobotSurface surface;
  SurfaceVelocity velocity = const SurfaceVelocity(0, 0);
  late final three.ShaderMaterial floorMaterial;
  late final three.ShaderMaterial skyMaterial;
  late final three.ShaderMaterial atmosphereMaterial;
  late final three.Points pointCloud;
  late final three.Float32BufferAttribute _cloudAttribute;
  late final double radius;
  late final vm.Vector3 center;
  Map<String, double> positions = const {};
  Map<String, vm.Matrix4> transforms = {};
  List<vm.Vector3> cloud = const [];
  double groundOffset = 0;
  static const defaultPitch = 0.05, defaultZoom = 1.35;
  double yaw = math.pi, pitch = defaultPitch, zoom = defaultZoom;
  bool _hasPose = false, _disposed = false;
  BodyPosture? _bodyPosture;
  double? _lastMeasuredYaw;
  double bodyYaw = 0;
  vm.Matrix4 bodyRotation = vm.Matrix4.identity();

  static three.BufferGeometry _geometry(UrdfMesh mesh) {
    final vertices = Float32List(mesh.triangles * 9);
    final normals = mesh.vertexNormals ?? Float32List(vertices.length);
    for (var i = 0; i < mesh.triangles; i++) {
      vertices.setRange(i * 9, i * 9 + 9, mesh.data, i * 12);
      if (mesh.vertexNormals == null) {
        for (var k = 0; k < 9; k += 3) {
          normals.setRange(i * 9 + k, i * 9 + k + 3, mesh.data, i * 12 + 9);
        }
      }
    }
    return three.BufferGeometry()
      ..setAttributeFromString(
        'position',
        three.Float32BufferAttribute(vertices, 3),
      )
      ..setAttributeFromString(
        'normal',
        three.Float32BufferAttribute(normals, 3),
      )
      ..computeBoundingSphere();
  }

  void updatePose(Map<String, double> pose) {
    if (_disposed || (_hasPose && mapEquals(positions, pose))) return;
    positions = Map.unmodifiable(pose);
    transforms = model.linkTransforms(positions);
    for (final entry in transforms.entries) {
      final link = links[entry.key]!;
      link.matrix.storage.setAll(0, entry.value.storage);
      link.matrixWorldNeedsUpdate = true;
    }
    _updateGround();
    _hasPose = true;
  }

  void updateBodyPosture(BodyPosture? posture) {
    // Missing/stale feedback freezes the last measured pose; the UI marks it unknown.
    if (_disposed) return;
    if (posture == null) return;
    final measuredYaw = posture.yaw;
    if (measuredYaw != null && measuredYaw.isFinite) {
      final previous = _lastMeasuredYaw;
      if (previous != null) {
        final delta = measuredYaw - previous;
        bodyYaw += math.atan2(math.sin(delta), math.cos(delta));
      } else if (posture.yawOrigin != null) {
        final delta = measuredYaw - posture.yawOrigin!;
        bodyYaw = math.atan2(math.sin(delta), math.cos(delta));
      }
      _lastMeasuredYaw = measuredYaw;
    }
    if (_bodyPosture == posture) return;
    _bodyPosture = posture;
    _updateGround();
  }

  three.BufferGeometry _groundGeometry() {
    final geometry = three.PlaneGeometry(24, 24, 160, 160);
    final positions = geometry.getAttributeFromString('position');
    // 3 cm cells around the feet, with progressively wider distant cells.
    double coordinate(double value) {
      final step = value.abs() / 12 * 80;
      final distance = step <= 64
          ? step * 0.03
          : 1.92 + 10.08 * math.pow((step - 64) / 16, 2);
      return value.sign * distance;
    }

    for (var i = 0; i < positions.count; i++) {
      positions.setXYZ(
        i,
        coordinate(positions.getX(i)),
        coordinate(positions.getY(i)),
        0.0,
      );
    }
    return geometry;
  }

  void _updateGround() {
    bodyRotation = vm.Matrix4.identity();
    final posture = _bodyPosture;
    if (posture != null) {
      bodyRotation = vm.Matrix4.rotationZ(bodyYaw)
        ..multiply(vm.Matrix4.rotationY(posture.pitch))
        ..multiply(vm.Matrix4.rotationX(posture.roll));
      // Q1 feedback matches the torso IMU. Remove the waist rotation already
      // represented by URDF joints before applying the measured torso tilt.
      if (model.name.toLowerCase().startsWith('q1')) {
        final torso = transforms['torso_link'];
        if (torso != null) {
          final inverse = vm.Matrix4.identity()
            ..setRotation(torso.getRotation());
          inverse.invert();
          bodyRotation.multiply(inverse);
        }
      }
    }
    final bounds = model.bounds(
      transforms: {
        for (final entry in transforms.entries)
          entry.key: vm.Matrix4.copy(bodyRotation)..multiply(entry.value),
      },
    );
    groundOffset = -bounds.min.z;
    chargingGlow.setHeightBounds(0, bounds.max.z + groundOffset);
    charging.updateAnchor(
      vm.Matrix4.translationValues(0, 0, groundOffset)
        ..multiply(bodyRotation)
        ..multiply(transforms[charging.link]!),
    );
    for (final object in [robot, pointCloud]) {
      object.matrixAutoUpdate = false;
      object.position.z = groundOffset;
      final matrix = vm.Matrix4.translationValues(0, 0, groundOffset)
        ..multiply(bodyRotation);
      object.matrix.storage.setAll(0, matrix.storage);
      object.matrixWorldNeedsUpdate = true;
    }
    (floorMaterial.uniforms['uRobot']['value'] as three.Vector2).setValues(
      bounds.center.x,
      bounds.center.y,
    );
    (floorMaterial.uniforms['uFootprint']['value'] as three.Vector2).setValues(
      math.max((bounds.max.x - bounds.min.x) * 0.6, 0.06),
      math.max((bounds.max.y - bounds.min.y) * 0.6, 0.06),
    );
    _updateSurfaceContacts();
  }

  void _updateSurfaceContacts() {
    final contacts = <SurfaceContact>[];
    var bodyContact = _bodyPosture?.lying ?? false;
    final band = math.max(radius * 0.035, 0.012);
    for (final entry in model.visuals.entries) {
      for (final visual in entry.value) {
        final mesh = model.meshes[visual.mesh];
        if (mesh == null) continue;
        final m =
            (vm.Matrix4.copy(bodyRotation)
                  ..multiply(transforms[entry.key]!)
                  ..multiply(visual.origin))
                .storage;
        final data = mesh.supportPoints ?? mesh.data;
        final stride = mesh.supportPoints == null ? 12 : 3;
        final count = mesh.supportPoints == null ? 9 : 3;
        var minX = double.infinity, minY = double.infinity;
        var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
        for (var i = 0; i < data.length; i += stride) {
          for (var k = 0; k < count; k += 3) {
            final x = data[i + k], y = data[i + k + 1], z = data[i + k + 2];
            final wz = m[2] * x + m[6] * y + m[10] * z + m[14] + groundOffset;
            if (wz > band) continue;
            final wx = m[0] * x + m[4] * y + m[8] * z + m[12];
            final wy = m[1] * x + m[5] * y + m[9] * z + m[13];
            minX = math.min(minX, wx);
            maxX = math.max(maxX, wx);
            minY = math.min(minY, wy);
            maxY = math.max(maxY, wy);
          }
        }
        if (!minX.isFinite) continue;
        contacts.add(
          SurfaceContact(
            (minX + maxX) / 2,
            (minY + maxY) / 2,
            math.max((maxX - minX) / 2, 0.035),
            math.max((maxY - minY) / 2, 0.035),
            key: '${entry.key}/${visual.mesh}',
          ),
        );
        bodyContact |= RegExp(
          'torso|pelvis|baselink|body',
        ).hasMatch(entry.key.toLowerCase());
      }
    }
    if (bodyContact && contacts.isNotEmpty) {
      final minX = contacts.map((c) => c.x - c.rx).reduce(math.min);
      final maxX = contacts.map((c) => c.x + c.rx).reduce(math.max);
      final minY = contacts.map((c) => c.y - c.ry).reduce(math.min);
      final maxY = contacts.map((c) => c.y + c.ry).reduce(math.max);
      surface.contacts = [
        SurfaceContact(
          (minX + maxX) / 2,
          (minY + maxY) / 2,
          (maxX - minX) / 2,
          (maxY - minY) / 2,
        ),
      ];
    } else {
      contacts.sort((a, b) => (b.rx * b.ry).compareTo(a.rx * a.ry));
      surface.contacts = contacts.take(4).toList();
    }
  }

  void updateVelocity(SurfaceVelocity value) {
    velocity = value;
    if (math.sqrt(
          value.forward * value.forward + value.lateral * value.lateral,
        ) <=
        0.025) {
      surface.animate(0, value.forward, value.lateral, bodyYaw);
    }
  }

  void updateCloud(List<vm.Vector3> points) {
    if (_disposed || listEquals(cloud, points)) return;
    cloud = List.unmodifiable(points.take(2000));
    final buffer = _cloudAttribute.array;
    for (var i = 0; i < cloud.length; i++) {
      buffer[i * 3] = cloud[i].x;
      buffer[i * 3 + 1] = cloud[i].y;
      buffer[i * 3 + 2] = cloud[i].z;
    }
    _cloudAttribute.needsUpdate = true;
    pointCloud.geometry!.setDrawRange(0, cloud.length);
    updateCamera();
  }

  double _editorInset = 0, _targetEditorInset = 0;
  double? _viewportWidth, _viewportHeight;

  void initializeRearView() {
    yaw = bodyYaw + math.pi;
    pitch = defaultPitch;
    zoom = defaultZoom;
    updateCamera();
  }

  void setEditorInset(double inset) => _targetEditorInset = inset;

  void _animateCamera(double dt, bool reducedMotion) {
    if ((_targetEditorInset - _editorInset).abs() < 0.01) return;
    final blend = reducedMotion
        ? 1.0
        : 1.0 - math.exp(-dt.clamp(0.0, 0.1) * 6.0);
    _editorInset += (_targetEditorInset - _editorInset) * blend;
    updateCamera();
  }

  void updateCamera({double? width, double? height}) {
    if (_disposed) return;
    width ??= _viewportWidth;
    height ??= _viewportHeight;
    if (width != null && height != null && width > 0 && height > 0) {
      _viewportWidth = width;
      _viewportHeight = height;
      camera.aspect = width / height;
      camera.fov = width < 540 ? 54 : 42;
      atmosphereMaterial.uniforms['uPointScale']['value'] =
          height / (2 * math.tan(camera.fov * math.pi / 360));
      camera.setViewOffset(
        width,
        height,
        _editorInset > 0 ? _editorInset / 2 : (width < 540 ? 0 : width * 0.04),
        width < 540 ? height * 0.14 : -height * 0.01,
        width,
        height,
      );
    }
    final distance = radius * 4.1 / zoom;
    camera.position.setValues(
      center.x + distance * math.cos(yaw) * math.cos(pitch),
      center.y + distance * math.sin(yaw) * math.cos(pitch),
      center.z + distance * math.sin(pitch),
    );
    camera.lookAt(three.Vector3(center.x, center.y, center.z));
    camera.updateProjectionMatrix();
  }

  final _environmentTextures = <String, three.Texture>{};
  bool _dark = true, _environmentInitialized = false;
  int _environmentGeneration = 0;
  Future<void>? _environmentLoad;

  Future<void> loadEnvironment() {
    if (_disposed) return Future<void>.value();
    if (!_environmentInitialized) {
      _environmentInitialized = true;
      _environmentLoad = _loadThemeEnvironment();
    }
    return _environmentLoad ?? Future<void>.value();
  }

  void _releaseEnvironment() {
    for (final (material, sampler, ready) in [
      (skyMaterial, 'uSnowPanorama', 'uHasSnowPanorama'),
      (skyMaterial, 'uMoonPanorama', 'uHasMoonPanorama'),
      (floorMaterial, 'uMoonSoil', 'uHasMoonSoil'),
      (floorMaterial, 'uSnowSoil', 'uHasSnowSoil'),
      (floorMaterial, 'uSnowNormal', 'uHasSnowNormal'),
    ]) {
      material.uniforms[sampler]['value'] = null;
      material.uniforms[ready]['value'] = 0.0;
    }
    for (final entry in _environmentTextures.entries) {
      three.Cache.remove('assets/environment/${entry.key}');
      entry.value.dispose();
    }
    _environmentTextures.clear();
  }

  Future<void> _loadThemeEnvironment() async {
    final generation = ++_environmentGeneration;
    _releaseEnvironment();
    final textures = _dark
        ? [
            (
              'moon-panorama.jpg',
              skyMaterial,
              'uMoonPanorama',
              'uHasMoonPanorama',
            ),
            ('moon-soil.jpg', floorMaterial, 'uMoonSoil', 'uHasMoonSoil'),
          ]
        : [
            (
              'snow-mountains.jpg',
              skyMaterial,
              'uSnowPanorama',
              'uHasSnowPanorama',
            ),
            ('snow-ground.jpg', floorMaterial, 'uSnowSoil', 'uHasSnowSoil'),
            ('snow-normal.png', floorMaterial, 'uSnowNormal', 'uHasSnowNormal'),
          ];
    for (final (asset, material, sampler, ready) in textures) {
      if (_disposed || generation != _environmentGeneration) return;
      try {
        final path = 'assets/environment/$asset';
        final texture = await three.TextureLoader().fromAsset(path);
        three.Cache.remove(path);
        if (texture == null) continue;
        if (_disposed || generation != _environmentGeneration) {
          texture.dispose();
          return;
        }
        texture.wrapS = three.RepeatWrapping;
        texture.wrapT = material == floorMaterial
            ? three.RepeatWrapping
            : three.ClampToEdgeWrapping;
        _environmentTextures[asset] = texture;
        material.uniforms[sampler]['value'] = texture;
        material.uniforms[ready]['value'] = 1.0;
      } catch (error) {
        debugPrint(
          'Robot 3D: environment texture $asset could not load: $error',
        );
      }
    }
  }

  void setDark(bool dark) {
    final changed = dark != _dark;
    _dark = dark;
    floorMaterial.uniforms['uDark']['value'] = dark ? 1.0 : 0.0;
    skyMaterial.uniforms['uDark']['value'] = dark ? 1.0 : 0.0;
    atmosphereMaterial.uniforms['uDark']['value'] = dark ? 1.0 : 0.0;
    scene.background = three.Color.fromHex32(dark ? 0x575c64 : 0xe0ebf5);
    if (changed && _environmentInitialized && !_disposed) {
      _environmentLoad = _loadThemeEnvironment();
      unawaited(_environmentLoad!);
    }
  }

  void animate(double dt, {bool reducedMotion = false}) {
    if (_disposed) return;
    _animateCamera(dt, reducedMotion);
    charging.animate(dt, reducedMotion: reducedMotion);
    chargingGlow.animate(dt, reducedMotion: reducedMotion,
      flowTime: charging.flowTime, arrivalPulse: charging.arrivalPulse);
    if (reducedMotion) return;
    surface.animate(dt, velocity.forward, velocity.lateral, bodyYaw);
    _skyTime += dt.clamp(0.0, 0.1);
    skyMaterial.uniforms['uTime']['value'] = _skyTime;
    atmosphereMaterial.uniforms['uTime']['value'] = _skyTime;
  }

  double _skyTime = 0;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _environmentGeneration++;
    _releaseEnvironment();
    scene.remove(charging.group);
    charging.dispose();
    scene.dispose();
    camera.dispose();
    links.clear();
    _geometries.clear();
    _materials.clear();
    _tintedMaterials.clear();
    _coloredMeshes.clear();
    _colorParts.clear();
  }
}
