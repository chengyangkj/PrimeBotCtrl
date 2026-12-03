import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ros_flutter_gui_app/basic/battery_telemetry.dart';
import 'package:ros_flutter_gui_app/l10n/app_localizations.dart';
import 'package:ros_flutter_gui_app/page/battery_status_chip.dart';
import 'package:ros_flutter_gui_app/page/robot_status_bar.dart';
import 'package:ros_flutter_gui_app/provider/ros_channel.dart';

void main() {
  test(
    'BMS charge direction and standard charge status are interpreted independently',
    () {
      expect(
        BatteryTelemetry.fromJson({'current': 1800}, isBms: true).chargeState,
        BatteryChargeState.charging,
      );
      expect(
        BatteryTelemetry.fromJson({'current': -1800}, isBms: true).chargeState,
        BatteryChargeState.discharging,
      );
      expect(
        BatteryTelemetry.fromJson({'current': 0}, isBms: true).chargeState,
        BatteryChargeState.idle,
      );
      expect(
        BatteryTelemetry.fromJson({'status': 1}, isBms: true).chargeState,
        BatteryChargeState.unknown,
      );
      expect(
        BatteryTelemetry.fromJson({
          'power_supply_status': 2,
          'current': 1,
        }, isBms: false).chargeState,
        BatteryChargeState.discharging,
      );
      expect(
        BatteryTelemetry.fromJson({
          'power_supply_status': 4,
        }, isBms: false).chargeState,
        BatteryChargeState.full,
      );
      expect(
        BatteryTelemetry.fromJson({
          'power_supply_status': 1,
        }, isBms: false).hasData,
        true,
      );
    },
  );

  testWidgets(
    'charging battery shows a green bolt and clears it on discharge or expiry',
    (tester) async {
      final channel = RosChannel(autoConnect: false);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: BatteryStatusChip(readings: channel.battery)),
        ),
      );
      await channel.bmsCallback({
        'remaining_capacity_percentage': 10,
        'current': 1800,
      });
      await tester.pump();
      final bolt = find.byKey(const ValueKey('battery-charging-indicator'));
      expect(bolt, findsOneWidget);
      expect(tester.widget<Icon>(bolt).color, Colors.green.shade400);
      expect(
        tester.widget<Tooltip>(find.byType(Tooltip).first).message,
        contains('充电中'),
      );
      expect(find.text('10%'), findsOneWidget);
      await channel.bmsCallback({
        'remaining_capacity_percentage': 10,
        'current': -1800,
      });
      await tester.pump();
      expect(bolt, findsNothing);
      await channel.bmsCallback({
        'remaining_capacity_percentage': 80,
        'current': 1800,
      });
      await tester.pump();
      expect(bolt, findsOneWidget);
      await tester.pump(RosChannel.batteryTimeout);
      expect(bolt, findsNothing);
      expect(find.text('—'), findsOneWidget);
      await channel.batteryCallback({
        'percentage': 1,
        'power_supply_status': 4,
      });
      await tester.pump();
      expect(
        find.byKey(const ValueKey('battery-full-indicator')),
        findsOneWidget,
      );
      expect(bolt, findsNothing);
      await tester.pumpWidget(const SizedBox());
      channel.dispose();
    },
  );
  test(
    'missing and invalid fields remain unknown; zero is a valid reading',
    () {
      final empty = BatteryTelemetry.fromJson({}, isBms: true);
      expect(empty.hasData, isFalse);
      final invalid = BatteryTelemetry.fromJson({
        'percentage': 2,
        'voltage': -1,
        'current': double.nan,
        'temperature': double.infinity,
        'charge': -1,
      }, isBms: false);
      expect(invalid.hasData, isFalse);
      final standard = BatteryTelemetry.fromJson({
        'percentage': 0,
        'voltage': 53.81,
        'current': 0,
        'charge': 4.628,
      }, isBms: false);
      expect(standard.percentage, 0);
      expect(standard.voltage, 53.81);
      expect(standard.current, 0);
      expect(standard.remainingCapacity, closeTo(4628, 0.001));
    },
  );

  testWidgets('stale readings expire and standard battery can resume', (
    tester,
  ) async {
    final channel = RosChannel(autoConnect: false);
    await channel.bmsCallback({'remaining_capacity_percentage': 80});
    await tester.pump(RosChannel.batteryTimeout);
    expect(channel.battery.value, isNull);
    await channel.batteryCallback({'percentage': 0.6});
    expect(channel.battery.value!.percentage, 60);
    await channel.destroyConnection();
    expect(channel.battery.value, isNull);
    channel.dispose();
  });

  testWidgets('top battery chip shows live units and updates open details', (
    tester,
  ) async {
    final readings = ValueNotifier<BatteryTelemetry?>(null);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 320,
            height: 50,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: BatteryStatusChip(readings: readings),
            ),
          ),
        ),
      ),
    );
    expect(find.text('—'), findsOneWidget);
    readings.value = BatteryTelemetry.fromJson({
      'remaining_capacity_percentage': 100,
      'voltage': 53810,
      'current': -40,
      'temperature': 46,
      'remaining_capacity': 4628,
      'cycle_count': 9,
    }, isBms: true);
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('horizontal-battery-icon')),
        matching: find.text('100%'),
      ),
      findsOneWidget,
    );
    expect(find.text('53.81 V  -0.04 A  46.0 °C'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('battery-status-indicator')));
    await tester.pumpAndSettle();
    expect(find.textContaining('剩余容量: 4628 mAh'), findsOneWidget);
    expect(find.textContaining('循环次数: 9'), findsOneWidget);
    readings.value = null;
    await tester.pump();
    expect(find.textContaining('53.81 V'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    readings.dispose();
  });
  testWidgets('status bar has no chips and fits narrow and wide screens', (
    tester,
  ) async {
    final channel = RosChannel(autoConnect: false);
    await channel.bmsCallback({
      'remaining_capacity_percentage': 100,
      'voltage': 53810,
      'current': -40,
      'temperature': 46,
    });
    for (final width in [320.0, 760.0]) {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: RobotStatusBar(channel: channel),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(RawChip), findsNothing);
      expect(find.byType(ActionChip), findsNothing);
      expect(find.text('— m/s'), findsOneWidget);
      expect(find.text('— °/s'), findsOneWidget);
      expect(find.textContaining('53.81 V'), findsOneWidget);
      expect(tester.getSize(find.byType(RobotStatusBar)).height, 30);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
    await channel.destroyConnection();
    channel.dispose();
  });
  testWidgets('real odometry notifies speed UI and stale values expire', (
    tester,
  ) async {
    final channel = RosChannel(autoConnect: false);
    var updates = 0;
    channel.robotSpeed_.addListener(() => updates++);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(width: 320, child: RobotStatusBar(channel: channel)),
        ),
      ),
    );
    expect(find.text('— m/s'), findsOneWidget);
    Map<String, dynamic> odom(double x, double z) => {
      'twist': {
        'twist': {
          'linear': {'x': x, 'y': 0},
          'angular': {'z': z},
        },
      },
    };
    await channel.odomCallback(odom(0.42, 0.5));
    await tester.pump();
    expect(find.text('0.42 m/s'), findsOneWidget);
    expect(find.text('28.6 °/s'), findsOneWidget);
    await channel.odomCallback(odom(-0.2, -0.1));
    await tester.pump();
    expect(find.text('-0.20 m/s'), findsOneWidget);
    expect(find.text('-5.7 °/s'), findsOneWidget);
    expect(updates, 2);
    await channel.odomCallback(odom(double.nan, 0));
    expect(updates, 2);
    await tester.pump(RosChannel.speedTimeout);
    expect(find.text('— m/s'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await channel.destroyConnection();
    channel.dispose();
  });
}
