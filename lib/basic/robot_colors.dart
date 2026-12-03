import 'urdf_model.dart';

enum RobotColorGroup { body, joints }

class RobotColorPart {
  const RobotColorPart(this.key, this.link, this.visual, this.group);
  final String key, link;
  final UrdfVisual visual;
  final RobotColorGroup group;

  static List<RobotColorPart> forModel(UrdfModel model) => [
    for (final entry in model.visuals.entries)
      for (var i = 0; i < entry.value.length; i++)
        RobotColorPart(
          '${model.name}/${entry.key}/$i',
          entry.key,
          entry.value[i],
          _group(entry.value[i].mesh),
        ),
  ];
  static RobotColorGroup _group(String mesh) {
    final name = mesh.toLowerCase().split('/').last;
    // These STL files contain compact motor housings and rotating connectors.
    // Yaw links, knee/elbow links and feet contain the limb shells themselves.
    final rotatingConnector = RegExp(
      r'(?:^|_)(?:hip_roll|shoulder_pitch|shoulder_roll|ankle_pitch|waist_roll)_link\.stl$',
    ).hasMatch(name);
    final hipMotor = RegExp(
      r'^(?:left|right)_hip_pitch_link\.stl$',
    ).hasMatch(name);
    return rotatingConnector || hipMotor
        ? RobotColorGroup.joints
        : RobotColorGroup.body;
  }
}

/// Null group colors preserve the model's original materials.
class RobotColors {
  RobotColors({this.body, this.joints, Map<String, int> parts = const {}})
    : parts = Map.unmodifiable(parts);
  final int? body, joints;
  final Map<String, int> parts;

  int colorFor(RobotColorPart part) =>
      parts[part.key] ??
      (part.group == RobotColorGroup.body ? body : joints) ??
      (part.visual.color & 0xffffff);

  RobotColors withModelColor(int? color, List<RobotColorPart> modelParts) =>
      RobotColors(
        body: body,
        joints: joints,
        parts: {
          ...parts,
          for (final part in modelParts)
            part.key: color ?? (part.visual.color & 0xffffff),
        },
      );

  RobotColors withGroup(
    RobotColorGroup group,
    int color,
    List<RobotColorPart> modelParts,
  ) {
    final overrides = Map<String, int>.of(parts);
    for (final part in modelParts.where((p) => p.group == group)) {
      overrides.remove(part.key);
    }
    return RobotColors(
      body: group == RobotColorGroup.body ? color : body,
      joints: group == RobotColorGroup.joints ? color : joints,
      parts: overrides,
    );
  }

  RobotColors withPart(String key, int? color) {
    final overrides = Map<String, int>.of(parts);
    if (color == null) {
      overrides.remove(key);
    } else {
      overrides[key] = color;
    }
    return RobotColors(body: body, joints: joints, parts: overrides);
  }

  Map<String, Object?> toJson() => {
    'body': body,
    'joints': joints,
    'parts': parts,
  };

  factory RobotColors.fromJson(Map<String, dynamic> json) {
    int? valid(Object? value) =>
        value is int && value >= 0 && value <= 0xffffff ? value : null;
    final parts = json['parts'];
    return RobotColors(
      body: valid(json['body']),
      joints: valid(json['joints']),
      parts: {
        if (parts is Map)
          for (final entry in parts.entries)
            if (entry.key is String && valid(entry.value) != null)
              entry.key as String: valid(entry.value)!,
      },
    );
  }
}
