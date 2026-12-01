import 'mc_action.dart';

enum RobotFamily { qSeries, quadruped, biped, hybrid, unknown }

class RobotIdentity {
  const RobotIdentity({
    this.series = '',
    this.name = '',
    this.family = RobotFamily.unknown,
  });
  final String series;
  final String name;
  final RobotFamily family;

  String get displayName =>
      series.trim().isNotEmpty
          ? series.trim()
          : switch (family) {
            RobotFamily.qSeries => 'Q 系列',
            RobotFamily.quadruped => '四足机器人',
            RobotFamily.biped => '两足机器人',
            RobotFamily.hybrid => '四足 / 两足机器人',
            RobotFamily.unknown => '机器人',
          };

  static RobotIdentity detect({
    String series = '',
    String name = '',
    List<RobotMove> moves = const [],
  }) {
    final type = series.trim().toUpperCase();
    final symbols = moves.map((move) => move.symbol).toSet();
    RobotFamily family;
    if (RegExp(r'^Q(?:\d|\b)').hasMatch(type) || type.contains('Q SERIES')) {
      family = RobotFamily.qSeries;
    } else if (type.startsWith('T1') ||
        type.startsWith('QD1') ||
        type.contains('QUADRUPED') ||
        type.contains('四足')) {
      family = RobotFamily.quadruped;
    } else if (type.contains('BIPED') ||
        type.contains('两足') ||
        type.contains('双足')) {
      family = RobotFamily.biped;
    } else if (moves.any((move) => move.id >= 1000) ||
        symbols.contains('STAND_UP') ||
        symbols.contains('STORE_DEFAULT')) {
      family = RobotFamily.qSeries;
    } else {
      final quad = symbols.any((symbol) => symbol.startsWith('QUADRUPED_'));
      final biped = symbols.any((symbol) => symbol.startsWith('BIPED_'));
      family =
          quad && biped
              ? RobotFamily.hybrid
              : quad
              ? RobotFamily.quadruped
              : biped
              ? RobotFamily.biped
              : RobotFamily.unknown;
    }
    return RobotIdentity(series: series.trim(), name: name, family: family);
  }
}
