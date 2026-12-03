import 'package:flutter/material.dart';
import 'package:ros_flutter_gui_app/basic/battery_telemetry.dart';
import 'package:ros_flutter_gui_app/l10n/app_localizations.dart';

class BatteryStatusChip extends StatelessWidget {
  const BatteryStatusChip({
    super.key,
    required this.readings,
    this.compact = false,
  });
  final ValueNotifier<BatteryTelemetry?> readings;
  final bool compact;

  String _summary(BatteryTelemetry? data, AppLocalizations l10n) {
    if (data == null) return 'BMS · ${l10n.battery_no_data}';
    return [
      data.isBms ? 'BMS' : l10n.battery_details,
      switch (data.chargeState) {
        BatteryChargeState.charging => l10n.battery_charging,
        BatteryChargeState.discharging => l10n.battery_discharging,
        BatteryChargeState.idle => l10n.battery_not_charging,
        BatteryChargeState.full => l10n.battery_full,
        BatteryChargeState.unknown => '',
      },
      if (data.percentage != null) '${data.percentage!.toStringAsFixed(0)}%',
      if (data.voltage != null) '${data.voltage!.toStringAsFixed(2)} V',
      if (data.current != null) '${data.current!.toStringAsFixed(2)} A',
      if (data.temperature != null)
        '${data.temperature!.toStringAsFixed(1)} °C',
    ].where((part) => part.isNotEmpty).join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ValueListenableBuilder<BatteryTelemetry?>(
      valueListenable: readings,
      builder: (context, data, _) => InkWell(
        key: const ValueKey('battery-status-indicator'),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Tooltip(
              message: _summary(data, l10n),
              child: _BatteryGauge(
                percentage: data?.percentage,
                chargeState: data?.chargeState ?? BatteryChargeState.unknown,
              ),
            ),
            if (data != null &&
                (data.voltage != null ||
                    data.current != null ||
                    (!compact && data.temperature != null)))
              const SizedBox(width: 8),
            if (data != null)
              Text(
                [
                  if (data.voltage != null)
                    '${data.voltage!.toStringAsFixed(2)} V',
                  if (data.current != null)
                    '${data.current!.toStringAsFixed(2)} A',
                  if (!compact && data.temperature != null)
                    '${data.temperature!.toStringAsFixed(1)} °C',
                ].join('  '),
              ),
          ],
        ),
        onTap: () => showDialog<void>(
          context: context,
          builder: (context) => ValueListenableBuilder<BatteryTelemetry?>(
            valueListenable: readings,
            builder: (context, current, _) => AlertDialog(
              title: Text(l10n.battery_details),
              content: SingleChildScrollView(
                child: Text(
                  [
                    _summary(current, l10n),
                    if (current?.power != null)
                      '${current!.power!.toStringAsFixed(2)} W',
                    if (current?.remainingCapacity != null)
                      '${l10n.battery_capacity}: ${current!.remainingCapacity!.toStringAsFixed(0)} mAh',
                    if (current?.cycleCount != null)
                      '${l10n.battery_cycles}: ${current!.cycleCount!.toStringAsFixed(0)}',
                    if (current?.isBms == true && current?.current != null)
                      l10n.battery_current_hint,
                  ].join('\n\n'),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(l10n.cancel),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BatteryGauge extends StatelessWidget {
  const _BatteryGauge({this.percentage, required this.chargeState});
  final double? percentage;
  final BatteryChargeState chargeState;

  @override
  Widget build(BuildContext context) {
    final foreground = Theme.of(context).colorScheme.onSurfaceVariant;
    final charging = chargeState == BatteryChargeState.charging;
    final full = chargeState == BatteryChargeState.full;
    final outline = charging || full
        ? Colors.green.shade400
        : percentage != null && percentage! <= 20
        ? Colors.red.shade400
        : foreground;
    return SizedBox(
      key: const ValueKey('horizontal-battery-icon'),
      width: 43,
      height: 18,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            width: 39,
            height: 18,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: outline, width: 1.3),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Padding(
                padding: const EdgeInsets.all(2.5),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: (percentage ?? 0) / 100,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: outline.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(1.5),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 40,
            top: 6,
            width: 3,
            height: 6,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: outline.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            width: charging || full ? 28 : 39,
            height: 18,
            child: Center(
              child: Text(
                percentage == null ? '—' : '${percentage!.toStringAsFixed(0)}%',
                key: const ValueKey('battery-percentage'),
                style: TextStyle(
                  fontSize: charging || full ? 9 : 10,
                  height: 1,
                  fontWeight: FontWeight.w600,
                  color: foreground,
                ),
              ),
            ),
          ),
          if (charging || full)
            Positioned(
              left: 28,
              top: 3,
              child: Icon(
                charging ? Icons.bolt : Icons.check,
                key: ValueKey(
                  charging
                      ? 'battery-charging-indicator'
                      : 'battery-full-indicator',
                ),
                size: 12,
                color: outline,
                semanticLabel: charging
                    ? AppLocalizations.of(context)!.battery_charging
                    : AppLocalizations.of(context)!.battery_full,
              ),
            ),
        ],
      ),
    );
  }
}
