/// Battery readings in display units. Missing or invalid fields remain unknown.
class BatteryTelemetry {
  const BatteryTelemetry({
    this.percentage,
    this.voltage,
    this.current,
    this.temperature,
    this.power,
    this.remainingCapacity,
    this.cycleCount,
    required this.isBms,
  });

  final double? percentage;
  final double? voltage;
  final double? current;
  final double? temperature;
  final double? power;
  final double? remainingCapacity;
  final double? cycleCount;
  final bool isBms;

  bool get hasData => [
    percentage,
    voltage,
    current,
    temperature,
    power,
    remainingCapacity,
    cycleCount,
  ].any((value) => value != null);

  factory BatteryTelemetry.fromJson(
    Map<String, dynamic> json, {
    required bool isBms,
  }) {
    double? read(String key, {double scale = 1, double? min, double? max}) {
      final raw = json[key];
      if (raw is! num || !raw.isFinite) return null;
      final value = raw.toDouble() * scale;
      if ((min != null && value < min) || (max != null && value > max)) {
        return null;
      }
      return value;
    }

    return BatteryTelemetry(
      isBms: isBms,
      percentage: read(
        isBms ? 'remaining_capacity_percentage' : 'percentage',
        scale: isBms ? 1 : 100,
        min: 0,
        max: 100,
      ),
      voltage: read('voltage', scale: isBms ? 0.001 : 1, min: 0),
      current: read('current', scale: isBms ? 0.001 : 1),
      temperature: read('temperature'),
      power: isBms ? read('power', scale: 0.001) : null,
      remainingCapacity: read(
        isBms ? 'remaining_capacity' : 'charge',
        scale: isBms ? 1 : 1000,
        min: 0,
      ),
      cycleCount: isBms ? read('cycle_count', min: 0) : null,
    );
  }
}
