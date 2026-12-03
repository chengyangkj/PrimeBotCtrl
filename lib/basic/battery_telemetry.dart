enum BatteryChargeState { unknown, charging, discharging, idle, full }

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
    this.chargeState = BatteryChargeState.unknown,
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
  final BatteryChargeState chargeState;

  bool get hasData =>
      chargeState != BatteryChargeState.unknown ||
      [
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

    final current = read('current', scale: isBms ? 0.001 : 1);
    // BMS explicitly defines positive current as charging. Its status bitmask
    // is not the sensor_msgs/BatteryState power_supply_status enumeration.
    final status = isBms ? null : json['power_supply_status'];
    final chargeState = switch (status) {
      1 => BatteryChargeState.charging,
      2 => BatteryChargeState.discharging,
      3 => BatteryChargeState.idle,
      4 => BatteryChargeState.full,
      _ =>
        current == null
            ? BatteryChargeState.unknown
            : current > 0
            ? BatteryChargeState.charging
            : current < 0
            ? BatteryChargeState.discharging
            : BatteryChargeState.idle,
    };
    return BatteryTelemetry(
      isBms: isBms,
      percentage: read(
        isBms ? 'remaining_capacity_percentage' : 'percentage',
        scale: isBms ? 1 : 100,
        min: 0,
        max: 100,
      ),
      voltage: read('voltage', scale: isBms ? 0.001 : 1, min: 0),
      current: current,
      chargeState: chargeState,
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
