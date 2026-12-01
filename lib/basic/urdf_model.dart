import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:xml/xml.dart';

String canonicalJointName(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'[_\-/ ]'), '')
    .replaceFirst(RegExp(r'joint$'), '');

Vector3 _vector(String? text, [Vector3? fallback]) {
  if (text == null) return fallback ?? Vector3.zero();
  final values = text.trim().split(RegExp(r'\s+')).map(double.parse).toList();
  if (values.length != 3 || values.any((v) => !v.isFinite))
    throw const FormatException('Invalid URDF vector');
  return Vector3(values[0], values[1], values[2]);
}

Matrix4 _origin(XmlElement? node) {
  final xyz = _vector(node?.getAttribute('xyz'));
  final rpy = _vector(node?.getAttribute('rpy'));
  return Matrix4.translation(xyz)
    ..multiply(Matrix4.rotationZ(rpy.z))
    ..multiply(Matrix4.rotationY(rpy.y))
    ..multiply(Matrix4.rotationX(rpy.x));
}

class UrdfVisual {
  UrdfVisual(this.mesh, this.origin, this.color);
  final String mesh;
  final Matrix4 origin;
  final int color;
}

class UrdfJoint {
  UrdfJoint({
    required this.name,
    required this.parent,
    required this.child,
    required this.type,
    required this.origin,
    required this.axis,
    this.mimic,
    this.multiplier = 1,
    this.offset = 0,
  });
  final String name, parent, child, type;
  final Matrix4 origin;
  final Vector3 axis;
  final String? mimic;
  final double multiplier, offset;
  bool get movable => type != 'fixed';
}

class UrdfMesh {
  UrdfMesh(this.data, {this.supportPoints, this.vertexNormals}) {
    if (data.isEmpty || data.length % 12 != 0 || data.any((v) => !v.isFinite)) {
      throw const FormatException('Invalid robot mesh');
    }
    if (supportPoints != null &&
        (supportPoints!.isEmpty ||
            supportPoints!.length % 3 != 0 ||
            supportPoints!.any((v) => !v.isFinite))) {
      throw const FormatException('Invalid robot contact points');
    }
    if (vertexNormals != null &&
        (vertexNormals!.length != triangles * 9 ||
            vertexNormals!.any((v) => !v.isFinite))) {
      throw const FormatException('Invalid robot vertex normals');
    }
  }
  // Each triangle stores its three vertices and one unit surface normal.
  final Float32List data;
  // Convex-hull vertices give exact extrema in every posed direction.
  final Float32List? supportPoints;
  final Float32List? vertexNormals;
  int get triangles => data.length ~/ 12;
}

class UrdfModel {
  UrdfModel._(this.name, this.root, this.visuals, this.joints, this.meshes);
  final String name, root;
  final Map<String, List<UrdfVisual>> visuals;
  final List<UrdfJoint> joints;
  final Map<String, UrdfMesh> meshes;
  List<UrdfJoint> get movableJoints =>
      joints.where((j) => j.movable && j.mimic == null).toList();

  factory UrdfModel.parse(
    String source, {
    Map<String, UrdfMesh> meshes = const {},
  }) {
    final robot = XmlDocument.parse(source).rootElement;
    final visuals = <String, List<UrdfVisual>>{};
    for (final link in robot.findElements('link')) {
      final name = link.getAttribute('name')!;
      visuals[name] = [];
      for (final visual in link.findElements('visual')) {
        final mesh = visual.getElement('geometry')?.getElement('mesh');
        if (mesh == null) continue;
        final filename = mesh
            .getAttribute('filename')!
            .split('/')
            .last
            .toLowerCase();
        final origin = _origin(visual.getElement('origin'));
        origin.scaleByVector3(
          _vector(mesh.getAttribute('scale'), Vector3.all(1)),
        );
        final rgba = visual
            .getElement('material')
            ?.getElement('color')
            ?.getAttribute('rgba');
        final c =
            rgba?.split(RegExp(r'\s+')).map(double.parse).toList() ??
            [0.8, 0.83, 0.88, 1.0];
        final color =
            ((c[3] * 255).round() << 24) |
            ((c[0] * 255).round() << 16) |
            ((c[1] * 255).round() << 8) |
            (c[2] * 255).round();
        visuals[name]!.add(UrdfVisual(filename, origin, color));
      }
    }
    final joints = <UrdfJoint>[];
    final children = <String>{};
    for (final node in robot.findElements('joint')) {
      final child = node.getElement('child')!.getAttribute('link')!;
      final parent = node.getElement('parent')!.getAttribute('link')!;
      if (!visuals.containsKey(child) ||
          !visuals.containsKey(parent) ||
          !children.add(child)) {
        throw const FormatException('Invalid URDF parent/child graph');
      }
      final mimic = node.getElement('mimic');
      final axis = _vector(
        node.getElement('axis')?.getAttribute('xyz'),
        Vector3(1, 0, 0),
      );
      if (axis.length == 0 && node.getAttribute('type') != 'fixed')
        throw const FormatException('Zero joint axis');
      if (axis.length > 0) axis.normalize();
      joints.add(
        UrdfJoint(
          name: node.getAttribute('name')!,
          parent: parent,
          child: child,
          type: node.getAttribute('type')!,
          origin: _origin(node.getElement('origin')),
          axis: axis,
          mimic: mimic?.getAttribute('joint'),
          multiplier: double.parse(mimic?.getAttribute('multiplier') ?? '1'),
          offset: double.parse(mimic?.getAttribute('offset') ?? '0'),
        ),
      );
    }
    final roots = visuals.keys
        .where((link) => !children.contains(link))
        .toList();
    if (roots.length != 1)
      throw const FormatException('URDF must have one root');
    final model = UrdfModel._(
      robot.getAttribute('name') ?? '',
      roots.single,
      visuals,
      joints,
      meshes,
    );
    if (model.linkTransforms({}).length != visuals.length)
      throw const FormatException('Disconnected URDF graph');
    return model;
  }

  static Future<UrdfModel> load(String kind, {AssetBundle? bundle}) async {
    final assets = bundle ?? rootBundle;
    final directory = 'assets/robots/$kind';
    final source = await assets.loadString('$directory/robot.urdf');
    final manifest =
        jsonDecode(await assets.loadString('$directory/meshes.json')) as Map;
    final meshes = <String, UrdfMesh>{};
    final support =
        jsonDecode(await assets.loadString('$directory/contact_points.json'))
            as Map;
    for (final entry in manifest.entries) {
      final bytes = await assets.load('$directory/meshes/${entry.value}');
      final normals = await assets.load(
        '$directory/meshes/${entry.value}.normals',
      );
      meshes[entry.key as String] = UrdfMesh(
        Float32List.view(
          bytes.buffer,
          bytes.offsetInBytes,
          bytes.lengthInBytes ~/ 4,
        ),
        supportPoints: Float32List.fromList(
          (support[entry.key] as List)
              .map((v) => (v as num).toDouble())
              .toList(),
        ),
        vertexNormals: Float32List.view(
          normals.buffer,
          normals.offsetInBytes,
          normals.lengthInBytes ~/ 4,
        ),
      );
    }
    final model = UrdfModel.parse(source, meshes: meshes);
    if (model.visuals.values
        .expand((v) => v)
        .any((v) => !meshes.containsKey(v.mesh))) {
      throw const FormatException('Robot visual mesh is missing');
    }
    return model;
  }

  Map<String, Matrix4> linkTransforms(Map<String, double> positions) {
    final angles = {
      for (final e in positions.entries) canonicalJointName(e.key): e.value,
    };
    double angle(UrdfJoint joint, Set<String> seen) {
      if (!seen.add(joint.name))
        throw const FormatException('Cyclic mimic joints');
      if (joint.mimic == null)
        return angles[canonicalJointName(joint.name)] ?? 0;
      final target = joints.firstWhere((j) => j.name == joint.mimic);
      return angle(target, seen) * joint.multiplier + joint.offset;
    }

    final transforms = <String, Matrix4>{root: Matrix4.identity()};
    final remaining = List<UrdfJoint>.of(joints);
    while (remaining.isNotEmpty) {
      final ready = remaining
          .where((j) => transforms.containsKey(j.parent))
          .toList();
      if (ready.isEmpty) throw const FormatException('Cyclic URDF graph');
      for (final joint in ready) {
        final transform = Matrix4.copy(transforms[joint.parent]!)
          ..multiply(joint.origin);
        if (joint.movable) {
          final value = angle(joint, {});
          if (!value.isFinite)
            throw const FormatException('Invalid joint angle');
          if (joint.type == 'prismatic') {
            transform.multiply(Matrix4.translation(joint.axis * value));
          } else if (joint.type == 'revolute' || joint.type == 'continuous') {
            transform.multiply(
              Matrix4.compose(
                Vector3.zero(),
                Quaternion.axisAngle(joint.axis, value),
                Vector3.all(1),
              ),
            );
          } else {
            throw FormatException('Unsupported joint type: ${joint.type}');
          }
        }
        transforms[joint.child] = transform;
        remaining.remove(joint);
      }
    }
    return transforms;
  }

  ({Vector3 center, double radius, Vector3 min, Vector3 max}) bounds({
    Map<String, Matrix4>? transforms,
  }) {
    final lo = Vector3.all(double.infinity),
        hi = Vector3.all(double.negativeInfinity);
    final pose = transforms ?? linkTransforms({});
    for (final entry in visuals.entries) {
      for (final visual in entry.value) {
        final matrix = Matrix4.copy(pose[entry.key]!)..multiply(visual.origin);
        final mesh = meshes[visual.mesh];
        if (mesh == null) continue;
        final m = matrix.storage;
        final data = mesh.supportPoints ?? mesh.data;
        final stride = mesh.supportPoints == null ? 12 : 3;
        final vertices = mesh.supportPoints == null ? 9 : 3;
        for (var i = 0; i < data.length; i += stride) {
          for (var k = 0; k < vertices; k += 3) {
            final x = data[i + k];
            final y = data[i + k + 1];
            final z = data[i + k + 2];
            final wx = m[0] * x + m[4] * y + m[8] * z + m[12];
            final wy = m[1] * x + m[5] * y + m[9] * z + m[13];
            final wz = m[2] * x + m[6] * y + m[10] * z + m[14];
            lo.x = math.min(lo.x, wx);
            lo.y = math.min(lo.y, wy);
            lo.z = math.min(lo.z, wz);
            hi.x = math.max(hi.x, wx);
            hi.y = math.max(hi.y, wy);
            hi.z = math.max(hi.z, wz);
          }
        }
      }
    }
    if (!lo.z.isFinite) {
      return (
        center: Vector3.zero(),
        radius: 0.5,
        min: Vector3.zero(),
        max: Vector3.zero(),
      );
    }
    return (
      center: (lo + hi) * 0.5,
      radius: (hi - lo).length * 0.5,
      min: lo,
      max: hi,
    );
  }
}
