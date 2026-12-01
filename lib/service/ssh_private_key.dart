import 'dart:convert';
import 'package:dartssh2/dartssh2.dart';
import 'package:file_selector/file_selector.dart';

class SshPrivateKeyFile {
  const SshPrivateKeyFile({required this.name, required this.content});
  final String name;
  final String content;
}

Future<SshPrivateKeyFile?> selectSshPrivateKey() async {
  // SSH key files often have no extension, so allow all file types.
  final file = await openFile();
  if (file == null) return null;
  if (await file.length() > 1024 * 1024) {
    throw const FormatException('Private key file is too large');
  }
  final content = utf8.decode(await file.readAsBytes()).trim();
  SSHKeyPair.isEncryptedPem(
    content,
  ); // Validate the format without a passphrase.
  return SshPrivateKeyFile(name: file.name, content: content);
}

List<SSHKeyPair> parseSshPrivateKey(String content, String passphrase) {
  try {
    final keys = SSHKeyPair.fromPem(
      content,
      passphrase.isEmpty ? null : passphrase,
    );
    if (keys.isEmpty) throw const FormatException('Empty private key');
    return keys;
  } catch (_) {
    // Parser errors must not expose any of the private key contents.
    throw const FormatException('Invalid SSH private key or passphrase');
  }
}

bool validateSshPrivateKey(({String content, String passphrase}) input) =>
    parseSshPrivateKey(input.content, input.passphrase).isNotEmpty;
