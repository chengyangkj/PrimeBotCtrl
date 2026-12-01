import 'dart:io';
import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ros_flutter_gui_app/service/ssh_private_key.dart';
import 'package:ros_flutter_gui_app/service/ssh_config.dart';

void main() {
  // These synthetic keys are public test fixtures, never deployment credentials.
  for (final name in ['id_ed25519', 'id_rsa', 'id_ecdsa']) {
    test('parses supported private key $name', () {
      final content = File('test/fixtures/ssh/$name').readAsStringSync();
      expect(SSHKeyPair.isEncryptedPem(content), isFalse);
      expect(parseSshPrivateKey(content, ''), hasLength(1));
    });
  }
  test('encrypted key requires its own correct passphrase', () {
    final content =
        File('test/fixtures/ssh/id_ed25519_encrypted').readAsStringSync();
    expect(SSHKeyPair.isEncryptedPem(content), isTrue);
    expect(parseSshPrivateKey(content, 'test-key-passphrase'), hasLength(1));
    expect(() => parseSshPrivateKey(content, ''), throwsFormatException);
    expect(() => parseSshPrivateKey(content, 'wrong'), throwsFormatException);
  });
  test(
    'public keys and invalid contents are rejected without exposing contents',
    () {
      const invalid = 'not-a-private-key-secret';
      expect(
        () => parseSshPrivateKey(invalid, ''),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            isNot(contains(invalid)),
          ),
        ),
      );
      final publicKey =
          File('test/fixtures/ssh/id_ed25519.pub').readAsStringSync();
      expect(() => parseSshPrivateKey(publicKey, ''), throwsFormatException);
    },
  );
  test(
    'key login does not require a login password and separates sudo from passphrase',
    () {
      const config = RobotSshConfig(
        username: 'robot',
        authMethod: SshAuthMethod.privateKey,
        privateKey: 'private-key-material',
        privateKeyPassphrase: 'key-phrase',
        sudoPassword: 'sudo-secret',
      );
      expect(config.isValid, isTrue);
      expect(config.installationPassword, 'sudo-secret');
      expect(
        config.redact('private-key-material key-phrase sudo-secret'),
        '•••• •••• ••••',
      );
      expect(
        const RobotSshConfig(
          username: 'robot',
          authMethod: SshAuthMethod.privateKey,
        ).isValid,
        isFalse,
      );
      expect(const RobotSshConfig(username: 'robot').isValid, isFalse);
    },
  );
}
