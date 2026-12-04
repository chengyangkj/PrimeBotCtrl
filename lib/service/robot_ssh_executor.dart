import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:math';
import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';
import 'rosbridge_install_script.dart';
import 'ssh_config.dart';
import 'ssh_private_key.dart';

class SshScriptResult {
  const SshScriptResult(this.stdout, this.stderr, this.exitCode);
  final String stdout, stderr;
  final int exitCode;
}

String buildSshScriptInvocation({required String marker, required bool sudo}) {
  if (!RegExp(r'^[A-Za-z0-9_]+$').hasMatch(marker))
    throw ArgumentError('Invalid script marker');
  final reader =
      'set +x; while IFS= read -r _primebot_header; do '
      'if [ "\$_primebot_header" = ${shellQuote(marker)} ]; then exec /bin/bash -s; fi; done; exit 1';
  final invocation = '/bin/bash -c ${shellQuote(reader)}';
  return sudo
      ? 'if [ "\$(id -u)" -eq 0 ]; then $invocation; '
            'else sudo -S -p "" -- $invocation; fi'
      : invocation;
}

/// Executes only the script supplied by the caller; never puts credentials in it.
class RobotSshExecutor {
  SSHClient? _client;
  bool _disposed = false, _running = false;

  Future<SshScriptResult> run({
    required String host,
    required RobotSshConfig config,
    required String script,
    required Future<bool> Function(String) verifyHost,
    bool sudo = false,
  }) async {
    if (_disposed || _running) throw StateError('SSH operation unavailable');
    if (kIsWeb)
      throw UnsupportedError('SSH requires the mobile or desktop app.');
    if (!config.isValid) throw ArgumentError('Invalid SSH configuration');
    _running = true;
    SSHClient? client;
    try {
      final identities = config.authMethod == SshAuthMethod.privateKey
          ? parseSshPrivateKey(config.privateKey, config.privateKeyPassphrase)
          : null;
      final socket = await SSHSocket.connect(
        host,
        config.port,
        timeout: const Duration(seconds: 15),
      );
      if (_disposed) {
        socket.destroy();
        throw StateError('SSH operation cancelled');
      }
      client = SSHClient(
        socket,
        username: config.username,
        identities: identities,
        onPasswordRequest: config.authMethod == SshAuthMethod.password
            ? () => config.password
            : null,
        onVerifyHostKey: (type, bytes) =>
            verifyHost('$type ${utf8.decode(bytes)}'),
      );
      _client = client;
      await client.authenticated.timeout(const Duration(minutes: 2));
      final marker =
          '_primebot_script_${DateTime.now().microsecondsSinceEpoch}_${Random.secure().nextInt(0x7fffffff)}';
      final command = buildSshScriptInvocation(marker: marker, sudo: sudo);
      final session = await client
          .execute(command)
          .timeout(const Duration(seconds: 15));
      final output = StringBuffer(), errors = StringBuffer();
      void collect(StringBuffer buffer, String chunk) {
        if (buffer.length + chunk.length > 2 * 1024 * 1024) {
          throw StateError('SSH response exceeded the expected size');
        }
        buffer.write(chunk);
      }

      final stdout = session.stdout
          .cast<List<int>>()
          .transform(utf8.decoder)
          .forEach((chunk) => collect(output, chunk));
      final stderr = session.stderr
          .cast<List<int>>()
          .transform(utf8.decoder)
          .forEach((chunk) => collect(errors, chunk));
      if (sudo) {
        session.stdin.add(
          Uint8List.fromList(utf8.encode('${config.installationPassword}\n')),
        );
      }
      session.stdin.add(Uint8List.fromList(utf8.encode('$marker\n$script\n')));
      unawaited(session.stdin.close());
      await Future.wait([
        session.done,
        stdout,
        stderr,
      ]).timeout(const Duration(seconds: 45));
      return SshScriptResult(
        output.toString(),
        errors.toString(),
        session.exitCode ?? -1,
      );
    } finally {
      client?.close();
      if (identical(_client, client)) _client = null;
      _running = false;
    }
  }

  void dispose() {
    _disposed = true;
    _client?.close();
  }
}
