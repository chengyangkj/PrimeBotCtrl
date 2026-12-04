import 'package:flutter/material.dart';
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:ros_flutter_gui_app/l10n/app_localizations.dart';
import 'package:ros_flutter_gui_app/page/robot_preflight_page.dart';
import 'package:ros_flutter_gui_app/service/robot_preflight_service.dart';
import 'package:ros_flutter_gui_app/service/ssh_config.dart';

const _config = RobotSshConfig(username: 'robot', password: 'secret');
const _path = '/robot/software/device_manager/bin/cfg/q1_v2d0_config.yaml';
HalConfigurationPlan _plan([
  String path = _path,
  bool changed = true,
]) => HalConfigurationPlan(
  path: path,
  hardwareVersion: 'v2d0',
  series: 'Q1',
  digest: 'before-digest',
  updatedDigest: 'after-digest',
  before: '- topic_name: /aima/hal/joint/state\n  enable_backends: [iceoryx]\n',
  after:
      '- topic_name: /aima/hal/joint/state\n  enable_backends: [iceoryx, ros2]\n',
  changed: changed,
  additions: changed ? ['ros2'] : [],
);

class _Store extends RobotSshConfigStore {
  _Store([this.config = _config]);
  RobotSshConfig? config;
  @override
  Future<RobotSshConfig?> load() async => config;
}

class _Service extends RobotPreflightService {
  bool? installed = false;
  List<HalConfigurationPlan> plans = [_plan()];
  int inspectedBridge = 0, inspectedHal = 0, applied = 0;
  String? lastHost;
  HalConfigurationPlan? selected;
  List<HalConfigurationPlan> selectedPlans = [];
  List<HalConfigurationPlan>? backups;
  int rollbackCalls = 0;
  Completer<HalInspection>? pending;
  String? applyError;
  @override
  Future<BridgeInspection> inspectBridge({
    required String host,
    required RobotSshConfig config,
    required Future<bool> Function(String) verifyHost,
  }) async {
    inspectedBridge++;
    lastHost = host;
    return BridgeInspection(installed: installed, detail: 'package inspection');
  }

  @override
  Future<HalInspection> inspectHal({
    required String host,
    required RobotSshConfig config,
    required Future<bool> Function(String) verifyHost,
  }) async {
    inspectedHal++;
    lastHost = host;
    if (pending != null) return pending!.future;
    return HalInspection('v2d0', plans, [], series: 'Q1');
  }

  @override
  Future<HalInspection?> inspectRollback({
    required String host,
    required RobotSshConfig config,
    required Future<bool> Function(String) verifyHost,
  }) async => backups == null
      ? null
      : HalInspection('v2d0', backups!, [], series: 'Q1', batchId: 'batch123');

  @override
  Future<HalApplyResult> applyBatch({
    required String host,
    required RobotSshConfig config,
    required HalInspection inspection,
    required Future<bool> Function(String) verifyHost,
    bool rollback = false,
  }) async {
    applied++;
    selectedPlans = inspection.plans.where((plan) => plan.changed).toList();
    selected = selectedPlans.firstOrNull;
    lastHost = host;
    if (applyError != null) throw StateError(applyError!);
    if (rollback) {
      rollbackCalls++;
      backups = null;
    } else {
      backups = [
        for (final plan in selectedPlans)
          HalConfigurationPlan(
            path: plan.path,
            hardwareVersion: plan.hardwareVersion,
            series: plan.series,
            digest: plan.updatedDigest,
            updatedDigest: plan.digest,
            before: plan.after,
            after: plan.before,
            changed: true,
            additions: [],
            configSource: 'Backup: original.primebot.bak',
          ),
      ];
    }
    plans = [
      for (final plan in inspection.plans)
        HalConfigurationPlan(
          path: plan.path,
          hardwareVersion: plan.hardwareVersion,
          series: plan.series,
          digest: plan.updatedDigest,
          updatedDigest: plan.updatedDigest,
          before: plan.after,
          after: plan.after,
          changed: false,
          additions: [],
        ),
    ];
    return HalApplyResult(
      changed: true,
      batchId: 'batch123',
      files: [
        for (final plan in selectedPlans)
          HalChangedFile(plan.path, 'original.primebot.bak'),
      ],
    );
  }
}

Future<void> _show(
  WidgetTester tester,
  _Service service, {
  bool connected = true,
  bool hal = false,
  RobotSshConfigStore? store,
  Future<void> Function(RobotSshConfig)? install,
  void Function(bool?)? completed,
}) async {
  tester.view.physicalSize = const Size(900, 500);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              final result = await showDialog<bool>(
                context: context,
                builder: (_) => RobotPreflightPage(
                  host: '192.168.8.10',
                  port: 9090,
                  service: service,
                  sshStore: store ?? _Store(),
                  connect: () async => connected,
                  waitForHal: () async => hal,
                  configureSsh: (_) async => _config,
                  installBridge: install ?? (_) async {},
                  verifyHost: (_, _, _) async => true,
                ),
              );
              completed?.call(result);
            },
            child: const Text('check'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('check'));
  await tester.pumpAndSettle();
}

Future<void> _configure(WidgetTester tester) async {
  final button = find.byKey(const ValueKey('preflight-enable-hal'));
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'configuration manager immediately shows loading before inspection completes',
    (tester) async {
      final service = _Service()..pending = Completer<HalInspection>();
      await _show(tester, service);
      await tester.tap(find.byKey(const ValueKey('preflight-enable-hal')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('正在读取 HAL 配置…'), findsOneWidget);
      expect(find.byKey(const ValueKey('hal-config-diff')), findsNothing);
      service.pending!.complete(
        HalInspection('v2d1', [_plan()], [], series: 'T1'),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('hal-config-diff')), findsOneWidget);
      expect(find.text('正在读取 HAL 配置…'), findsNothing);
    },
  );
  testWidgets(
    'rollback discovers backups and requires confirmation of all restore diffs',
    (tester) async {
      final service = _Service()
        ..plans = [
          _plan(),
          _plan('/robot/software/device_manager/bin/cfg/t1_v2d0_config.yaml'),
        ];
      await _show(tester, service);
      await _configure(tester);
      await tester.tap(find.byKey(const ValueKey('confirm-hal-changes')));
      await tester.pumpAndSettle();
      expect(service.applied, 1);
      await tester.tap(find.byKey(const ValueKey('hal-config-rollback')));
      await tester.pumpAndSettle();
      expect(service.rollbackCalls, 0);
      expect(find.text('确认回滚 2 个文件'), findsOneWidget);
      expect(find.textContaining('恢复备份批次'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('confirm-hal-changes')));
      await tester.pumpAndSettle();
      expect(service.rollbackCalls, 1);
      expect(find.textContaining('已回滚 2 个文件'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'missing bridge is inspected before any user-triggered installation',
    (tester) async {
      final service = _Service();
      var installs = 0;
      await _show(
        tester,
        service,
        connected: false,
        install: (_) async {
          installs++;
        },
      );
      expect(service.inspectedBridge, 1);
      expect(service.lastHost, '192.168.8.10');
      expect(installs, 0);
      expect(find.text('未安装'), findsOneWidget);
      final button = find.byKey(const ValueKey('preflight-enable-bridge'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(installs, 1);
      expect(find.byKey(const ValueKey('preflight-continue')), findsNothing);
    },
  );

  testWidgets('unknown installation status is not reported as missing', (
    tester,
  ) async {
    final service = _Service()..installed = null;
    await _show(tester, service, connected: false);
    expect(find.text('未安装'), findsNothing);
    expect(find.text('未就绪'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('preflight-enable-bridge')),
      findsOneWidget,
    );
  });

  testWidgets(
    'live HAL feedback automatically enters controls without footer buttons or verbose text',
    (tester) async {
      final service = _Service();
      bool? entered;
      await _show(
        tester,
        service,
        hal: true,
        store: _Store(null),
        completed: (value) => entered = value,
      );
      expect(service.inspectedBridge, 0);
      expect(service.inspectedHal, 0);
      expect(entered, true);
      expect(find.byKey(const ValueKey('robot-preflight-page')), findsNothing);
      expect(find.byKey(const ValueKey('preflight-continue')), findsNothing);
    },
  );

  testWidgets(
    'HAL review uses the input IP and cancellation never changes configuration',
    (tester) async {
      final service = _Service();
      await _show(tester, service);
      expect(find.byKey(const ValueKey('preflight-hal-host')), findsNothing);
      await _configure(tester);
      expect(service.lastHost, '192.168.8.10');
      expect(
        find.byKey(const ValueKey('hal-configuration-page')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('hal-config-diff')), findsOneWidget);
      expect(find.textContaining('--- $_path'), findsOneWidget);
      expect(
        find.textContaining('-   enable_backends: [iceoryx]'),
        findsOneWidget,
      );
      expect(
        find.textContaining('+   enable_backends: [iceoryx, ros2]'),
        findsOneWidget,
      );
      expect(service.applied, 0);
      await tester.tap(find.byKey(const ValueKey('close-hal-configuration')));
      await tester.pumpAndSettle();
      expect(service.applied, 0);
      expect(
        find.byKey(const ValueKey('preflight-restart-required')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'confirmed HAL changes show backup and manual restart requirement',
    (tester) async {
      final service = _Service();
      await _show(tester, service);
      await _configure(tester);
      await tester.tap(find.byKey(const ValueKey('confirm-hal-changes')));
      await tester.pumpAndSettle();
      expect(service.applied, 1);
      expect(service.selected!.path, _path);
      expect(find.textContaining('original.primebot.bak'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('close-hal-configuration')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('preflight-restart-required')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'all matching configuration diffs require explicit batch confirmation',
    (tester) async {
      final second = _plan(
        '/robot/software/device_manager/bin/cfg/t1_v1d5_config.yaml',
      );
      final service = _Service()..plans = [_plan(), second];
      await _show(tester, service);
      await _configure(tester);
      expect(find.byKey(const ValueKey('hal-config-diff')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text(second.path),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(second.path), findsWidgets);
      expect(service.applied, 0);
      await tester.tap(find.byKey(const ValueKey('confirm-hal-changes')));
      await tester.pumpAndSettle();
      expect(service.selectedPlans, hasLength(2));
      expect(service.selectedPlans.contains(second), true);
    },
  );

  testWidgets(
    'already-enabled HAL and stale-file failure do not claim successful changes',
    (tester) async {
      final service = _Service()..plans = [_plan(_path, false)];
      await _show(tester, service);
      await _configure(tester);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('confirm-hal-changes')),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.byKey(const ValueKey('close-hal-configuration')));
      await tester.pumpAndSettle();
      service.plans = [_plan()];
      service.applyError = 'Configuration changed since inspection';
      await _configure(tester);
      await tester.tap(find.byKey(const ValueKey('confirm-hal-changes')));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Configuration changed since inspection'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('preflight-restart-required')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
