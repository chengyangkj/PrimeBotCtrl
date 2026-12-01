import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

enum SshAuthMethod { password, privateKey }

class RobotSshConfig {
  static const defaultWorkspaceSetup = '/robot/software/interface/setup.bash';
  const RobotSshConfig({
    required this.username,
    this.password = '',
    this.authMethod = SshAuthMethod.password,
    this.privateKey = '',
    this.privateKeyName = '',
    this.privateKeyPassphrase = '',
    this.sudoPassword = '',
    this.port = 22,
    this.rosDistro = '',
    this.workspaceSetup = defaultWorkspaceSetup,
    this.domainId = 0,
  });

  final String username;
  final String password;
  final SshAuthMethod authMethod;
  final String privateKey;
  final String privateKeyName;
  final String privateKeyPassphrase;
  final String sudoPassword;

  String get installationPassword =>
      authMethod == SshAuthMethod.password ? password : sudoPassword;

  String redact(String text) {
    for (final secret in [
      password,
      privateKeyPassphrase,
      sudoPassword,
      privateKey,
      ...privateKey.split('\n').where((line) => line.length > 16),
    ]) {
      if (secret.isNotEmpty) text = text.replaceAll(secret, '••••');
    }
    return text;
  }

  final int port;
  final String rosDistro;
  final String workspaceSetup;
  final int domainId;

  bool get isValid =>
      username.trim().isNotEmpty &&
      (authMethod == SshAuthMethod.password
          ? password.isNotEmpty && !password.contains(RegExp(r'[\r\n]'))
          : privateKey.trim().isNotEmpty) &&
      !installationPassword.contains(RegExp(r'[\r\n]')) &&
      port > 0 &&
      port <= 65535 &&
      domainId >= 0 &&
      domainId <= 232;
}

/// One global SSH configuration; trusted host fingerprints remain per robot.
class RobotSshConfigStore {
  const RobotSshConfigStore();
  // The macOS login keychain supports local development builds without
  // requiring an Apple development certificate or a shared access group.
  static const _secure = FlutterSecureStorage(
    mOptions: MacOsOptions(
      accountName: 'primebot_ros2_app.ssh',
      useDataProtectionKeyChain: false,
    ),
  );
  String _key(String host) => 'robot_ssh_${Uri.encodeComponent(host.trim())}';

  static const _globalKey = 'robot_ssh_global';

  List<String> _legacyKeys(SharedPreferences prefs) {
    return prefs.getKeys().where((key) {
        if (!key.startsWith('robot_ssh_') ||
            key == _globalKey ||
            key.endsWith('_hostkey')) {
          return false;
        }
        final value = prefs.get(key);
        if (value is! String) return false;
        try {
          final data = jsonDecode(value);
          return data is Map &&
              data['username'] is String &&
              data['port'] is int;
        } catch (_) {
          return false;
        }
      }).toList()
      ..sort();
  }

  Future<RobotSshConfig?> load() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_globalKey)) {
      final config = await _loadAt(_globalKey);
      if (config != null &&
          prefs.getBool('ssh_workspace_default_applied') != true) {
        final data =
            jsonDecode(prefs.getString(_globalKey)!) as Map<String, dynamic>;
        if ((data['workspaceSetup'] as String? ?? '').isEmpty) {
          data['workspaceSetup'] = RobotSshConfig.defaultWorkspaceSetup;
          await prefs.setString(_globalKey, jsonEncode(data));
        }
        await prefs.setBool('ssh_workspace_default_applied', true);
        return _loadAt(_globalKey);
      }
      return config;
    }
    final legacy = _legacyKeys(prefs);
    if (legacy.isEmpty) return null;
    // Prefer the robot currently selected in the app when upgrading old data.
    final preferred = _key(prefs.getString('robotIp') ?? '');
    final key = legacy.contains(preferred) ? preferred : legacy.first;
    final config = await _loadAt(key);
    if (config == null) return null;
    if (config.workspaceSetup.isEmpty) {
      final data = jsonDecode(prefs.getString(key)!) as Map<String, dynamic>;
      data['workspaceSetup'] = RobotSshConfig.defaultWorkspaceSetup;
      await prefs.setString(key, jsonEncode(data));
    }
    final migrated = (await _loadAt(key))!;
    await save(migrated);
    return migrated;
  }

  Future<RobotSshConfig?> _loadAt(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null) return null;
    final json = jsonDecode(raw) as Map<String, dynamic>;
    final password = await _secure.read(key: '${key}_password') ?? '';
    final keyRaw = await _secure.read(key: '${key}_private_credentials');
    final keyData =
        keyRaw == null
            ? <String, dynamic>{}
            : jsonDecode(keyRaw) as Map<String, dynamic>;
    return RobotSshConfig(
      authMethod:
          json['authMethod'] == 'privateKey'
              ? SshAuthMethod.privateKey
              : SshAuthMethod.password,
      privateKey: keyData['privateKey'] as String? ?? '',
      privateKeyName: json['privateKeyName'] as String? ?? '',
      privateKeyPassphrase: keyData['passphrase'] as String? ?? '',
      sudoPassword: keyData['sudoPassword'] as String? ?? '',
      username: json['username'] as String,
      password: password,
      port: json['port'] as int,
      rosDistro: json['rosDistro'] as String? ?? '',
      workspaceSetup:
          json['workspaceSetup'] as String? ??
          RobotSshConfig.defaultWorkspaceSetup,
      domainId: json['domainId'] as int? ?? 0,
    );
  }

  Future<void> save(RobotSshConfig config) async {
    await _secure.write(
      key: '${_globalKey}_password',
      value: config.authMethod == SshAuthMethod.password ? config.password : '',
    );
    final privateCredentialsKey = '${_globalKey}_private_credentials';
    if (config.authMethod == SshAuthMethod.privateKey) {
      await _secure.write(
        key: privateCredentialsKey,
        value: jsonEncode({
          'privateKey': config.privateKey,
          'passphrase': config.privateKeyPassphrase,
          'sudoPassword': config.sudoPassword,
        }),
      );
    } else {
      await _secure.delete(key: privateCredentialsKey);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _globalKey,
      jsonEncode({
        'username': config.username,
        'authMethod': config.authMethod.name,
        'privateKeyName':
            config.authMethod == SshAuthMethod.privateKey
                ? config.privateKeyName
                : '',
        'port': config.port,
        'rosDistro': config.rosDistro,
        'workspaceSetup': config.workspaceSetup,
        'domainId': config.domainId,
      }),
    );
    await prefs.setBool('ssh_workspace_default_applied', true);
    await _removeLegacyConfigurations(prefs);
  }

  Future<void> _removeLegacyConfigurations(SharedPreferences prefs) async {
    for (final key in _legacyKeys(prefs)) {
      await _secure.delete(key: '${key}_password');
      await _secure.delete(key: '${key}_private_credentials');
      await prefs.remove(key);
    }
  }

  Future<String?> fingerprint(String host, int port) async =>
      (await SharedPreferences.getInstance()).getString(
        '${_key(host)}_${port}_hostkey',
      );

  Future<void> trust(String host, int port, String fingerprint) async {
    await (await SharedPreferences.getInstance()).setString(
      '${_key(host)}_${port}_hostkey',
      fingerprint,
    );
  }
}
