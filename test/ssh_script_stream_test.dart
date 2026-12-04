import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:ros_flutter_gui_app/service/robot_ssh_executor.dart';

void main() {
  for (final mode in ['normal', 'root', 'sudo-password', 'sudo-passwordless']) {
    test(
      'streamed script executes safely for $mode without credentials in command',
      () async {
        const marker = '_primebot_test_script_marker';
        const password = r'password-$(should_not_execute)';
        final command = buildSshScriptInvocation(
          marker: marker,
          sudo: mode != 'normal',
        );
        expect(command.length, lessThan(1024));
        expect(command, isNot(contains(password)));
        final prelude = mode == 'normal'
            ? ''
            : '''
id() { printf '%s\\n' ${mode == 'root' ? '0' : '1000'}; }
sudo() {
 ${mode == 'sudo-password' ? 'IFS= read -r ignored_password' : ':'}
 while [ "\$#" -gt 0 ]; do
  case "\$1" in -S) shift ;; -p) shift 2 ;; --) shift; break ;; *) break ;; esac
 done
 "\$@"
}
''';
        final process = await Process.start('/bin/bash', [
          '-c',
          prelude + command,
        ]);
        final output = process.stdout.toList(),
            errors = process.stderr.toList();
        if (mode != 'normal') process.stdin.writeln(password);
        process.stdin.writeln(marker);
        process.stdin.writeln('set -e');
        process.stdin.writeln('#${'x' * 100000}');
        process.stdin.writeln("printf 'STREAM_OK\\n'");
        await process.stdin.close();
        expect(await process.exitCode, 0, reason: '${await errors}');
        expect(
          String.fromCharCodes((await output).expand((chunk) => chunk)),
          'STREAM_OK\n',
        );
      },
    );
  }
}
