import 'dart:async';
import 'dart:io';
import 'package:ros_flutter_gui_app/service/ssh_private_key.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ros_flutter_gui_app/l10n/app_localizations.dart';
import 'package:ros_flutter_gui_app/page/robot_connect_page.dart';
import 'package:ros_flutter_gui_app/page/setting_page.dart';
import 'package:ros_flutter_gui_app/provider/them_provider.dart';
import 'package:ros_flutter_gui_app/provider/ros_channel.dart';
import 'package:ros_flutter_gui_app/service/rosbridge_installer.dart';
import 'package:ros_flutter_gui_app/service/ssh_config.dart';

class FakeSshStore extends RobotSshConfigStore {
  FakeSshStore(this.config);
  RobotSshConfig? config;
  @override
  Future<void> save(RobotSshConfig value) async => config = value;
  @override
  Future<RobotSshConfig?> load() async => config;
}

class FailedRosChannel extends RosChannel {
  FailedRosChannel() : super(autoConnect: false);
  String? requestedUrl;
  @override
  Future<bool> connect(String url) async {
    requestedUrl = url;
    return false;
  }
}

class SuccessfulRosChannel extends FailedRosChannel {
  @override
  Future<bool> connect(String url) async {
    requestedUrl = url;
    return true;
  }
}

class FakeInstaller extends RosbridgeInstaller {
  final done = Completer<void>();
  int? requestedPort;
  RobotSshConfig? requestedConfig;
  @override
  Future<void> install({
    required String host,
    required int bridgePort,
    required RobotSshConfig config,
    required void Function(String) onLog,
    required Future<bool> Function(String) verifyHost,
  }) async {
    requestedPort = bridgePort;
    requestedConfig = config;
    onLog('Downloading robot packages...\n');
    await done.future;
    throw StateError('Simulated installation failure');
  }
}

void main() {
  testWidgets('connection page keeps edited address after theme changes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Primebot',
      packageName: 'primebot',
      version: 'test',
      buildNumber: '1',
      buildSignature: '',
    );
    final theme = ThemeProvider();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: theme,
        child: Consumer<ThemeProvider>(
          builder:
              (context, provider, _) => MaterialApp(
                themeMode: provider.themeMode,
                theme: ThemeData.light(),
                darkTheme: ThemeData.dark(),
                locale: const Locale('zh'),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: const RobotConnectionPage(),
              ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '192.168.8.10');
    expect(find.byType(TextFormField), findsOneWidget);
    expect(find.text('primeBot IP'), findsOneWidget);
    expect(find.text('SSH 配置'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('port-settings')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byType(TextFormField).at(1))
          .controller!
          .text,
      '9090',
    );
    await tester.enterText(find.byType(TextFormField).at(1), '9091');
    theme.updateThemeMode(ThemeMode.dark.index);
    await tester.pumpAndSettle();
    expect(find.text('192.168.8.10'), findsOneWidget);
    expect(find.text('9091'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '连接机器人'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'installation streams logs before completion and retains failures',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      PackageInfo.setMockInitialValues(
        appName: 'Primebot',
        packageName: 'primebot',
        version: 'test',
        buildNumber: '1',
        buildSignature: '',
      );
      final installer = FakeInstaller();
      final channel = FailedRosChannel();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            Provider<RosChannel>.value(value: channel),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: RobotConnectionPage(
              installer: installer,
              sshStore: FakeSshStore(
                const RobotSshConfig(username: 'robot', password: 'secret'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('port-settings')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(1), '9092');
      await tester.tap(find.byKey(const ValueKey('port-settings')));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '连接机器人'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(installer.requestedPort, isNull);
      expect(channel.requestedUrl, 'ws://127.0.0.1:9092');
      expect(find.text('用户名'), findsNothing);
      await tester.tap(find.text('一键安装并启动'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(installer.requestedPort, 9092);
      final progressDialog = find.byKey(
        const ValueKey('installation-progress-dialog'),
      );
      final closeButton = find.byKey(
        const ValueKey('close-installation-dialog'),
      );
      expect(progressDialog, findsOneWidget);
      expect(
        find.descendant(of: progressDialog, matching: find.text('正在安装…')),
        findsOneWidget,
      );
      expect(tester.widget<TextButton>(closeButton).onPressed, isNull);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(progressDialog, findsOneWidget);
      expect(
        find.textContaining('Downloading robot packages...'),
        findsOneWidget,
      );
      await tester.binding.setSurfaceSize(const Size(390, 520));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pump();
      expect(closeButton.hitTestable(), findsOneWidget);
      expect(
        find.textContaining('Downloading robot packages...').hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      expect(installer.done.isCompleted, isFalse);
      installer.done.complete();
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Simulated installation failure'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Downloading robot packages...'),
        findsOneWidget,
      );
      expect(progressDialog, findsOneWidget);
      expect(tester.widget<TextButton>(closeButton).onPressed, isNotNull);
      expect(tester.takeException(), isNull);
      await tester.tap(closeButton);
      await tester.pumpAndSettle();
      expect(progressDialog, findsNothing);
      expect(
        find.textContaining('Downloading robot packages...'),
        findsNothing,
      );
      expect(find.widgetWithText(FilledButton, '连接机器人'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      channel.dispose();
    },
  );

  testWidgets('failed connection opens SSH setup and cancel does not install', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Primebot',
      packageName: 'primebot',
      version: 'test',
      buildNumber: '1',
      buildSignature: '',
    );
    final installer = FakeInstaller();
    final channel = FailedRosChannel();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          Provider<RosChannel>.value(value: channel),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RobotConnectionPage(
            sshStore: FakeSshStore(null),
            installer: installer,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '连接机器人'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('自动安装ROS bridge'), findsOneWidget);
    expect(find.text('用户名'), findsOneWidget);
    expect(find.text('密码（同时用于 sudo）'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(installer.requestedPort, isNull);
    await tester.pumpWidget(const SizedBox());
    channel.dispose();
  });

  testWidgets('saving SSH credentials without selecting install only saves', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final installer = FakeInstaller();
    final channel = FailedRosChannel();
    final store = FakeSshStore(null);
    await tester.pumpWidget(
      Provider<RosChannel>.value(
        value: channel,
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RobotConnectionPage(sshStore: store, installer: installer),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '连接机器人'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    final fields = find.descendant(
      of: dialog,
      matching: find.byType(TextFormField),
    );
    expect(fields, findsNWidgets(2));
    await tester.enterText(fields.at(0), 'robot');
    await tester.enterText(fields.at(1), 'secret');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(store.config?.username, 'robot');
    expect(installer.requestedPort, isNull);
    await tester.pumpWidget(const SizedBox());
    channel.dispose();
  });

  testWidgets(
    'SSH login switches methods and saves a selected local private key',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      PackageInfo.setMockInitialValues(
        appName: 'Primebot',
        packageName: 'primebot',
        version: 'test',
        buildNumber: '1',
        buildSignature: '',
      );
      final store = FakeSshStore(null);
      final channel = FailedRosChannel();
      final installer = FakeInstaller();
      final content = File('test/fixtures/ssh/id_ed25519').readAsStringSync();
      final selections = <SshPrivateKeyFile?>[
        null,
        SshPrivateKeyFile(name: 'id_ed25519', content: content),
      ];
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            Provider<RosChannel>.value(value: channel),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: RobotConnectionPage(
              sshStore: store,
              installer: installer,
              privateKeyPicker: () async => selections.removeAt(0),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '连接机器人'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextFormField),
            )
            .first,
        'robot',
      );
      await tester.enterText(
        find.byKey(const ValueKey('ssh-password')),
        'login-secret',
      );
      await tester.tap(find.text('私钥'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ssh-password')), findsNothing);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('请选择私钥文件'), findsOneWidget);
      expect(store.config, isNull);
      final picker = find.byKey(const ValueKey('choose-ssh-private-key'));
      await tester.ensureVisible(picker);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      expect(find.text('选择私钥文件'), findsOneWidget);
      expect(store.config, isNull);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      expect(find.text('id_ed25519'), findsOneWidget);
      await tester.ensureVisible(find.text('密码').last);
      await tester.tap(find.text('密码').last);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextFormField>(find.byKey(const ValueKey('ssh-password')))
            .controller!
            .text,
        'login-secret',
      );
      await tester.tap(find.text('私钥'));
      await tester.pumpAndSettle();
      expect(find.text('id_ed25519'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('ssh-sudo-password')),
      );
      await tester.enterText(
        find.byKey(const ValueKey('ssh-sudo-password')),
        'sudo-secret',
      );
      await tester.runAsync(() async {
        await tester.tap(find.text('保存'));
        for (var attempt = 0; attempt < 50 && store.config == null; attempt++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await tester.pumpAndSettle();
      expect(
        store.config,
        isNotNull,
        reason: find
            .byType(Text)
            .evaluate()
            .map((e) => (e.widget as Text).data)
            .join(' | '),
      );
      expect(store.config!.authMethod, SshAuthMethod.privateKey);
      expect(store.config!.privateKey, content);
      expect(store.config!.privateKeyName, 'id_ed25519');
      expect(store.config!.sudoPassword, 'sudo-secret');
      expect(store.config!.password, isEmpty);
      expect(installer.requestedPort, isNull);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, '连接机器人'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SSH 配置'));
      await tester.pumpAndSettle();
      expect(find.text('id_ed25519'), findsOneWidget);
      expect(
        tester
            .widget<SegmentedButton<SshAuthMethod>>(
              find.byType(SegmentedButton<SshAuthMethod>),
            )
            .selected,
        {SshAuthMethod.privateKey},
      );
      expect(find.byKey(const ValueKey('ssh-password')), findsNothing);
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('ssh-sudo-password')),
            )
            .controller!
            .text,
        'sudo-secret',
      );
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      channel.dispose();
    },
  );

  testWidgets(
    'settings edits the same global SSH config reused by connection',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'mapTopic': '/custom_map',
        'tempConfig': 4,
        'version': 'previous',
      });
      PackageInfo.setMockInitialValues(
        appName: 'Primebot',
        packageName: 'primebot',
        version: 'test',
        buildNumber: '1',
        buildSignature: '',
      );
      final store = FakeSshStore(
        const RobotSshConfig(
          username: 'saved-user',
          password: 'saved-password',
        ),
      );
      final channel = FailedRosChannel();
      final installer = FakeInstaller();
      await tester.pumpWidget(
        Provider<RosChannel>.value(
          value: channel,
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routes: {'/setting': (_) => SettingsPage(sshStore: store)},
            home: RobotConnectionPage(sshStore: store, installer: installer),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('mapTopic'), isFalse);
      expect(prefs.containsKey('tempConfig'), isFalse);
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      expect(find.text('默认配置模版'), findsNothing);
      expect(find.text('机器人类型'), findsNothing);
      expect(find.textContaining('saved-user'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('settings-ssh')));
      await tester.pumpAndSettle();
      expect(find.byType(CheckboxListTile), findsNothing);
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextFormField),
      );
      expect(
        tester.widget<TextFormField>(fields.first).controller!.text,
        'saved-user',
      );
      expect(
        tester
            .widget<TextFormField>(find.byKey(const ValueKey('ssh-password')))
            .controller!
            .text,
        'saved-password',
      );
      await tester.enterText(fields.first, 'updated-user');
      await tester.enterText(
        find.byKey(const ValueKey('ssh-password')),
        'updated-password',
      );
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(store.config!.username, 'updated-user');
      expect(find.textContaining('updated-user'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '192.168.9.99');
      await tester.tap(find.widgetWithText(FilledButton, '连接机器人'));
      await tester.pumpAndSettle();
      expect(find.textContaining('updated-user'), findsOneWidget);
      expect(find.text('用户名'), findsNothing);
      await tester.tap(find.text('一键安装并启动'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(installer.requestedConfig!.password, 'updated-password');
      expect(installer.requestedConfig!.username, 'updated-user');
      installer.done.complete();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('close-installation-dialog')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      channel.dispose();
    },
  );

  testWidgets('successful ROS connection opens robot view without SSH setup', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final channel = SuccessfulRosChannel();
    await tester.pumpWidget(
      Provider<RosChannel>.value(
        value: channel,
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routes: {'/robot': (_) => const Scaffold(body: Text('Robot opened'))},
          home: RobotConnectionPage(sshStore: FakeSshStore(null)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '连接机器人'));
    await tester.pumpAndSettle();
    expect(find.text('Robot opened'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pumpWidget(const SizedBox());
    channel.dispose();
  });
}
