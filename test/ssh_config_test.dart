import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ros_flutter_gui_app/service/ssh_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  test(
    'one global configuration is reused across robot addresses and keeps passwords secure',
    () async {
      const store = RobotSshConfigStore();
      const config = RobotSshConfig(
        username: 'robot',
        password: 'private-password',
        port: 2222,
        rosDistro: 'jazzy',
        domainId: 42,
      );
      await store.save(config);
      final saved = await store.load();
      expect(saved!.password, config.password);
      expect(saved.port, 2222);
      expect(saved.rosDistro, 'jazzy');
      expect(saved.domainId, 42);
      await (await SharedPreferences.getInstance()).setString(
        'robotIp',
        '192.168.1.11',
      );
      expect((await store.load())!.password, config.password);
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys()) {
        expect('${prefs.get(key)}', isNot(contains(config.password)));
      }
    },
  );

  test(
    'private key secrets stay in secure storage and switching removes them',
    () async {
      const store = RobotSshConfigStore();
      const config = RobotSshConfig(
        username: 'robot',
        authMethod: SshAuthMethod.privateKey,
        privateKey: 'test-private-key-material',
        privateKeyName: 'id_ed25519',
        privateKeyPassphrase: 'key-passphrase',
        sudoPassword: 'sudo-password',
      );
      await store.save(config);
      final saved = (await store.load())!;
      expect(saved.authMethod, SshAuthMethod.privateKey);
      expect(saved.privateKey, config.privateKey);
      expect(saved.privateKeyName, config.privateKeyName);
      expect(saved.privateKeyPassphrase, config.privateKeyPassphrase);
      expect(saved.sudoPassword, config.sudoPassword);
      expect(saved.password, isEmpty);
      expect(
        (await const RobotSshConfigStore().load())!.privateKey,
        config.privateKey,
      );
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys()) {
        for (final secret in [
          config.privateKey,
          config.privateKeyPassphrase,
          config.sudoPassword,
        ]) {
          expect('${prefs.get(key)}', isNot(contains(secret)));
        }
      }
      await store.save(
        const RobotSshConfig(username: 'robot', password: 'password-login'),
      );
      final switched = (await store.load())!;
      expect(switched.authMethod, SshAuthMethod.password);
      expect(switched.privateKey, isEmpty);
      expect(switched.privateKeyPassphrase, isEmpty);
      expect(switched.sudoPassword, isEmpty);
      expect(switched.password, 'password-login');
    },
  );

  test('legacy saved configurations continue using password login', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'robot_ssh_robot.local',
      '{"username":"robot","port":22}',
    );
    await const FlutterSecureStorage().write(
      key: 'robot_ssh_robot.local_password',
      value: 'legacy-password',
    );
    final saved = (await const RobotSshConfigStore().load())!;
    expect(saved.authMethod, SshAuthMethod.password);
    expect(saved.password, 'legacy-password');
    expect(saved.isValid, isTrue);
  });

  test(
    'migration keeps current robot credentials and removes extra configurations',
    () async {
      final prefs = await SharedPreferences.getInstance();
      const secure = FlutterSecureStorage();
      await prefs.setString('robotIp', 'z-robot.local');
      await prefs.setString(
        'robot_ssh_a-robot.local',
        '{"username":"other","port":22}',
      );
      await secure.write(
        key: 'robot_ssh_a-robot.local_password',
        value: 'other-password',
      );
      await prefs.setString(
        'robot_ssh_z-robot.local',
        '{"username":"selected","port":2222,"authMethod":"privateKey","privateKeyName":"id_ed25519"}',
      );
      await secure.write(
        key: 'robot_ssh_z-robot.local_private_credentials',
        value:
            '{"privateKey":"selected-key","passphrase":"key-phrase","sudoPassword":"sudo-secret"}',
      );
      const store = RobotSshConfigStore();
      await store.trust('z-robot.local', 2222, 'known-host');
      final config = (await store.load())!;
      expect(config.username, 'selected');
      expect(config.privateKey, 'selected-key');
      expect(config.privateKeyPassphrase, 'key-phrase');
      expect(config.sudoPassword, 'sudo-secret');
      expect(config.port, 2222);
      expect(prefs.containsKey('robot_ssh_a-robot.local'), isFalse);
      expect(prefs.containsKey('robot_ssh_z-robot.local'), isFalse);
      expect(
        await secure.read(key: 'robot_ssh_a-robot.local_password'),
        isNull,
      );
      expect(
        await secure.read(key: 'robot_ssh_z-robot.local_private_credentials'),
        isNull,
      );
      expect(await store.fingerprint('z-robot.local', 2222), 'known-host');
      expect(
        (await const RobotSshConfigStore().load())!.privateKey,
        'selected-key',
      );
    },
  );

  test(
    'new global settings replace the previous single configuration',
    () async {
      const store = RobotSshConfigStore();
      expect(await store.load(), isNull);
      await store.save(
        const RobotSshConfig(username: 'first', password: 'first-password'),
      );
      await store.save(
        const RobotSshConfig(username: 'second', password: 'second-password'),
      );
      expect((await store.load())!.username, 'second');
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where((key) => key.startsWith('robot_ssh_')).toList(),
        ['robot_ssh_global'],
      );
    },
  );

  test(
    'workspace setup defaults to the provided robot interface environment',
    () async {
      const config = RobotSshConfig(username: 'run', password: 'test-password');
      expect(config.workspaceSetup, '/robot/software/interface/setup.bash');
      const store = RobotSshConfigStore();
      await store.save(config);
      expect((await store.load())!.workspaceSetup, config.workspaceSetup);
    },
  );

  test(
    'old blank workspace gets the default once while explicit settings remain editable',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'robot_ssh_global',
        '{"username":"run","port":22,"workspaceSetup":""}',
      );
      const store = RobotSshConfigStore();
      expect(
        (await store.load())!.workspaceSetup,
        RobotSshConfig.defaultWorkspaceSetup,
      );
      await store.save(
        const RobotSshConfig(
          username: 'run',
          password: 'test-password',
          workspaceSetup: '',
        ),
      );
      expect((await store.load())!.workspaceSetup, isEmpty);
      await store.save(
        const RobotSshConfig(
          username: 'run',
          password: 'test-password',
          workspaceSetup: '/custom/setup.bash',
        ),
      );
      expect((await store.load())!.workspaceSetup, '/custom/setup.bash');
    },
  );

  test('trusted fingerprints are isolated by robot and SSH port', () async {
    const store = RobotSshConfigStore();
    await store.trust('192.168.1.10', 22, 'ssh-ed25519 SHA256:sample');
    expect(
      await store.fingerprint('192.168.1.10', 22),
      'ssh-ed25519 SHA256:sample',
    );
    expect(await store.fingerprint('192.168.1.10', 2222), isNull);
    expect(await store.fingerprint('192.168.1.11', 22), isNull);
  });
}
