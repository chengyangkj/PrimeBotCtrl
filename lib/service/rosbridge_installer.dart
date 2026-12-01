import 'dart:async';
import 'dart:convert';
import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';
import 'rosbridge_install_script.dart';
import 'ssh_config.dart';
import 'ssh_private_key.dart';

class RosbridgeInstaller {
  SSHClient? _client;
  bool _disposed = false;

  Future<void> install({
    required String host,
    required int bridgePort,
    required RobotSshConfig config,
    required void Function(String) onLog,
    required Future<bool> Function(String fingerprint) verifyHost,
  }) async {
    if (_disposed) throw StateError('Installer disposed');
    if (kIsWeb) {
      throw UnsupportedError('SSH requires the mobile or desktop app.');
    }
    final script = buildRosbridgeInstallScript(config, bridgePort);
    final identities =
        config.authMethod == SshAuthMethod.privateKey
            ? parseSshPrivateKey(config.privateKey, config.privateKeyPassphrase)
            : null;
    onLog('SSH: ${config.username}@$host:${config.port}\n');
    final socket = await SSHSocket.connect(
      host,
      config.port,
      timeout: const Duration(seconds: 15),
    );
    if (_disposed) {
      socket.destroy();
      throw StateError('Installer disposed');
    }
    final client = SSHClient(
      socket,
      username: config.username,
      identities: identities,
      onPasswordRequest:
          config.authMethod == SshAuthMethod.password
              ? () => config.password
              : null,
      onVerifyHostKey:
          (type, bytes) => verifyHost('$type ${utf8.decode(bytes)}'),
    );
    _client = client;
    try {
      // Host verification may involve the user, so allow time for that dialog.
      await client.authenticated.timeout(const Duration(minutes: 2));
      onLog('SSH 已连接，正在检查端口和已有 ROS bridge 服务...\n');
      // root needs no sudo; other accounts may use passwordless sudo.
      final command =
          'if [ "\$(id -u)" -eq 0 ]; then /bin/bash -c ${shellQuote(script)}; '
          'else sudo -S -p "" -- /bin/bash -c ${shellQuote(script)}; fi';
      final session = await client
          .execute(command)
          .timeout(const Duration(seconds: 15));
      final stdoutDone = session.stdout
          .cast<List<int>>()
          .transform(utf8.decoder)
          .forEach(onLog);
      final stderrDone = session.stderr
          .cast<List<int>>()
          .transform(utf8.decoder)
          .forEach(onLog);
      session.stdin.add(
        Uint8List.fromList(utf8.encode('${config.installationPassword}\n')),
      );
      unawaited(session.stdin.close());
      await Future.wait([
        session.done,
        stdoutDone,
        stderrDone,
      ]).timeout(const Duration(minutes: 15));
      if (session.exitCode != 0) {
        throw StateError(
          'Installation failed (exit code ${session.exitCode ?? 'unknown'}).',
        );
      }
      onLog('ROS bridge 已就绪。\n');
    } finally {
      client.close();
      if (identical(_client, client)) _client = null;
    }
  }

  void dispose() {
    _disposed = true;
    _client?.close();
    _client = null;
  }
}
