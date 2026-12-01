import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math_64.dart' as vm;

String _frame(String value) => value.replaceFirst(RegExp(r'^/+'), '');

class ObstacleCloud extends ChangeNotifier {
  static const timeout = Duration(seconds: 2);
  List<vm.Vector3> points = const [];
  String frame = '';
  final _transforms = <String, _CloudTransform>{};
  Timer? _expiry, _notification;
  bool _disposed = false;

  void _notify() {
    if (_disposed) return;
    _notification ??= Timer(const Duration(milliseconds: 100), () {
      _notification = null;
      notifyListeners();
    });
  }

  void receive(Map<String, dynamic> message) {
    final parsed = decodePointCloud(message);
    frame = _frame(message['header']?['frame_id'] as String? ?? '');
    points = parsed;
    _expiry?.cancel();
    _expiry = Timer(timeout, () {
      points = const [];
      _notify();
    });
    _notify();
  }

  void receiveTransforms(
    Map<String, dynamic> message, {
    bool isStatic = false,
  }) {
    final transforms = message['transforms'];
    if (transforms is! List) return;
    for (final value in transforms) {
      if (value is! Map) continue;
      final parent = _frame(value['header']?['frame_id'] as String? ?? '');
      final child = _frame(value['child_frame_id'] as String? ?? '');
      final t = value['transform']?['translation'],
          r = value['transform']?['rotation'];
      if (parent.isEmpty || child.isEmpty || t is! Map || r is! Map) continue;
      final values = [t['x'], t['y'], t['z'], r['x'], r['y'], r['z'], r['w']];
      if (values.any((n) => n is! num || !n.isFinite)) continue;
      final numbers = values.map((n) => (n as num).toDouble()).toList();
      final q = vm.Quaternion(numbers[3], numbers[4], numbers[5], numbers[6]);
      if (q.length < 0.001) continue;
      q.normalize();
      _transforms[child] = _CloudTransform(
        parent,
        vm.Matrix4.compose(
          vm.Vector3(numbers[0], numbers[1], numbers[2]),
          q,
          vm.Vector3.all(1),
        ),
        DateTime.now(),
        isStatic,
      );
    }
    if (points.isNotEmpty) _notify();
  }

  vm.Matrix4? _toRoot(String target) {
    if (frame.isEmpty) return null;
    if (frame == target) return vm.Matrix4.identity();
    final queue = <(String, vm.Matrix4)>[(frame, vm.Matrix4.identity())];
    final seen = <String>{frame};
    final now = DateTime.now();
    for (var i = 0; i < queue.length && i < 128; i++) {
      final (current, matrix) = queue[i];
      for (final entry in _transforms.entries) {
        final edge = entry.value;
        if (!edge.isStatic && now.difference(edge.received) > timeout) continue;
        String? next;
        vm.Matrix4? step;
        if (entry.key == current) {
          next = edge.parent;
          step = edge.matrix;
        } else if (edge.parent == current) {
          next = entry.key;
          step = vm.Matrix4.inverted(edge.matrix);
        }
        if (next == null || !seen.add(next)) continue;
        final result = vm.Matrix4.copy(step!)..multiply(matrix);
        if (next == target) return result;
        queue.add((next, result));
      }
    }
    return null;
  }

  List<vm.Vector3> inRobotFrame(String root, Map<String, vm.Matrix4> links) {
    if (points.isEmpty) return const [];
    final matrix = _toRoot(_frame(root)) ?? links[frame];
    if (matrix == null) return const [];
    return [
      for (final point in points) matrix.transformed3(point),
    ].where((p) => p.length <= 8).toList();
  }

  void clear() {
    _expiry?.cancel();
    points = const [];
    frame = '';
    _transforms.clear();
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _expiry?.cancel();
    _notification?.cancel();
    super.dispose();
  }
}

class _CloudTransform {
  _CloudTransform(this.parent, this.matrix, this.received, this.isStatic);
  final String parent;
  final vm.Matrix4 matrix;
  final DateTime received;
  final bool isStatic;
}

List<vm.Vector3> decodePointCloud(
  Map<String, dynamic> message, {
  int maxPoints = 2000,
}) {
  final width = message['width'],
      height = message['height'],
      step = message['point_step'],
      rowStep = message['row_step'];
  if (width is! int ||
      height is! int ||
      step is! int ||
      rowStep is! int ||
      width <= 0 ||
      height <= 0 ||
      step <= 0 ||
      rowStep < width * step) {
    throw const FormatException('Invalid point cloud layout');
  }
  final fields = message['fields'];
  if (fields is! List) throw const FormatException('Missing point fields');
  final xyz = <String, (int, int)>{};
  for (final field in fields) {
    if (field is! Map || !['x', 'y', 'z'].contains(field['name'])) continue;
    final offset = field['offset'], type = field['datatype'];
    if (offset is! int ||
        type is! int ||
        ![7, 8].contains(type) ||
        offset < 0 ||
        offset + (type == 7 ? 4 : 8) > step) {
      throw const FormatException('Unsupported point coordinates');
    }
    xyz[field['name']] = (offset, type);
  }
  if (xyz.length != 3) throw const FormatException('Missing XYZ coordinates');
  final raw = message['data'];
  final Uint8List bytes;
  if (raw is String) {
    if (raw.length > 24 * 1024 * 1024)
      throw const FormatException('Point cloud too large');
    bytes = base64Decode(raw);
  } else if (raw is List &&
      raw.length <= 16 * 1024 * 1024 &&
      raw.every((n) => n is int && n >= 0 && n <= 255)) {
    bytes = Uint8List.fromList(raw.cast<int>());
  } else {
    throw const FormatException('Invalid point cloud data');
  }
  if (bytes.length < (height - 1) * rowStep + width * step)
    throw const FormatException('Truncated point cloud');
  final data = ByteData.sublistView(bytes),
      endian = message['is_bigendian'] == true ? Endian.big : Endian.little;
  double read(int base, String name) {
    final (offset, type) = xyz[name]!;
    return type == 7
        ? data.getFloat32(base + offset, endian)
        : data.getFloat64(base + offset, endian);
  }

  final points = <vm.Vector3>[];
  final stride = math.max(1, (width * height / maxPoints).ceil());
  for (var i = 0; i < width * height; i += stride) {
    final base = (i ~/ width) * rowStep + (i % width) * step;
    final x = read(base, 'x'), y = read(base, 'y'), z = read(base, 'z');
    if (x.isFinite && y.isFinite && z.isFinite) points.add(vm.Vector3(x, y, z));
  }
  return points;
}
