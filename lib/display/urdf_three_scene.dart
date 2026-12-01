import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:three_js/three_js.dart' as three;
import 'package:vector_math/vector_math_64.dart' as vm;
import 'package:ros_flutter_gui_app/basic/urdf_model.dart';
import 'package:ros_flutter_gui_app/basic/body_posture.dart';
import 'package:ros_flutter_gui_app/basic/surface_motion.dart';
import 'robot_ground_shader.dart';
import 'robot_sky_shader.dart';
import 'robot_water.dart';

/// GPU geometry is immutable. Telemetry changes only link matrices and uniforms.
class UrdfThreeScene {
  UrdfThreeScene(this.model) {
    final bounds = model.bounds();
    radius = bounds.radius;
    center = bounds.center - vm.Vector3(0, 0, bounds.min.z + radius * 0.2);
    camera.up.setValues(0, 0, 1);
    scene.add(robot);
    for (final entry in model.visuals.entries) {
      final link = three.Group()..matrixAutoUpdate = false;
      links[entry.key] = link;
      robot.add(link);
      for (final visual in entry.value) {
        final mesh = model.meshes[visual.mesh];
        if (mesh == null) continue;
        final geometry = _geometries.putIfAbsent(
          visual.mesh,
          () => _geometry(mesh),
        );
        final material = _materials.putIfAbsent(
          visual.color,
          () => three.MeshStandardMaterial.fromMap({
            'color': visual.color & 0xffffff,
            'metalness': 0.22,
            'roughness': 0.48,
            'opacity': ((visual.color >> 24) & 255) / 255,
            'transparent': ((visual.color >> 24) & 255) < 255,
          }),
        );
        final object = three.Mesh(geometry, material)..matrixAutoUpdate = false;
        object.matrix.storage.setAll(0, visual.origin.storage);
        link.add(object);
      }
    }
    floorMaterial = three.ShaderMaterial.fromMap({
      'uniforms': <String, dynamic>{
        'uTime': {'value': 0.0},
        'uRadius': {'value': math.max(radius * 1.55, 0.6)},
        'uDark': {'value': 1.0},
        'uRobot': {'value': three.Vector2()},
        'uFootprint': {'value': three.Vector2(0.4, 0.4)},
      },
      'vertexShader': robotGroundVertexShader,
      'fragmentShader': robotGroundFragmentShader,
    });
    water = RobotWater(floorMaterial);
    floor = three.Mesh(three.PlaneGeometry(200, 200), floorMaterial)
      ..name = 'robot-water-surface';
    skyMaterial = three.ShaderMaterial.fromMap({
      'uniforms': <String, dynamic>{
        'uDark': {'value': 1.0},
        'uTime': {'value': 0.0},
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
  final links = <String, three.Group>{};
  final _geometries = <String, three.BufferGeometry>{};
  final _materials = <int, three.Material>{};
  late final three.Mesh floor;
  late final RobotWater water;
  SurfaceVelocity velocity = const SurfaceVelocity(0, 0);
  late final three.ShaderMaterial floorMaterial;
  late final three.ShaderMaterial skyMaterial;
  late final three.Points pointCloud;
  late final three.Float32BufferAttribute _cloudAttribute;
  late final double radius;
  late final vm.Vector3 center;
  Map<String, double> positions = const {};
  Map<String, vm.Matrix4> transforms = {};
  List<vm.Vector3> cloud = const [];
  double groundOffset = 0;
  double yaw = -0.65, pitch = 0.28, zoom = 1;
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
    _updateWaterContacts();
  }

  void _updateWaterContacts() {
    final contacts = <WaterContact>[];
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
          WaterContact(
            (minX + maxX) / 2,
            (minY + maxY) / 2,
            math.max((maxX - minX) / 2, 0.035),
            math.max((maxY - minY) / 2, 0.035),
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
      water.contacts = [
        WaterContact(
          (minX + maxX) / 2,
          (minY + maxY) / 2,
          (maxX - minX) / 2,
          (maxY - minY) / 2,
        ),
      ];
    } else {
      contacts.sort((a, b) => (b.rx * b.ry).compareTo(a.rx * a.ry));
      water.contacts = contacts.take(4).toList();
    }
  }

  void updateVelocity(SurfaceVelocity value) => velocity = value;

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

  void updateCamera({double? width, double? height}) {
    if (_disposed) return;
    if (width != null && height != null && width > 0 && height > 0) {
      camera.aspect = width / height;
      camera.fov = width < 540 ? 54 : 42;
      camera.setViewOffset(
        width,
        height,
        width < 540 ? 0 : width * 0.04,
        width < 540 ? height * 0.14 : -height * 0.01,
        width,
        height,
      );
    }
    final distance =
        (cloud.isEmpty ? radius * 4.1 : math.max(radius * 4.1, 3.0)) / zoom;
    camera.position.setValues(
      center.x + distance * math.cos(yaw) * math.cos(pitch),
      center.y + distance * math.sin(yaw) * math.cos(pitch),
      center.z + distance * math.sin(pitch),
    );
    camera.lookAt(three.Vector3(center.x, center.y, center.z));
    camera.updateProjectionMatrix();
  }

  void setDark(bool dark) {
    floorMaterial.uniforms['uDark']['value'] = dark ? 1.0 : 0.0;
    skyMaterial.uniforms['uDark']['value'] = dark ? 1.0 : 0.0;
    scene.background = three.Color.fromHex32(dark ? 0x07121c : 0xd6e6ef);
  }

  void animate(double dt, {bool reducedMotion = false}) {
    if (_disposed || reducedMotion) return;
    water.animate(dt, velocity.forward, velocity.lateral, bodyYaw);
    skyMaterial.uniforms['uTime']['value'] =
        floorMaterial.uniforms['uTime']['value'];
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    scene.dispose();
    camera.dispose();
    links.clear();
    _geometries.clear();
    _materials.clear();
  }
}
