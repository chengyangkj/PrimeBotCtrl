import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:ros_flutter_gui_app/service/rosbridge_install_script.dart';
import 'package:ros_flutter_gui_app/service/ssh_config.dart';

void main() {
  test(
    'launcher loads guarded user bashrc once and preserves arguments',
    () async {
      final root = await Directory.systemTemp.createTemp('primebot-bashrc-');
      try {
        const config = RobotSshConfig(username: 'robot', password: 'secret');
        final script = buildRosbridgeInstallScript(config, 9090);
        final environment = script
            .split("cat <<'USER_ENV'\n")[1]
            .split('\nUSER_ENV')[0];
        final launcher = File('${root.path}/launcher with spaces.sh');
        await launcher.writeAsString('''
$environment
printf 'CONFIG=%s LOADS=%s ARG=%s\\n' "\${FASTRTPS_DEFAULT_PROFILES_FILE:-}" "\${BASHRC_LOADS:-0}" "\$1"
exit 0
''');
        final bashrc = File('${root.path}/.bashrc');
        await bashrc.writeAsString(r'''
case $- in *i*) ;; *) return ;; esac
export FASTRTPS_DEFAULT_PROFILES_FILE='/vendor/new version/dds.xml'
export BASHRC_LOADS=$((${BASHRC_LOADS:-0} + 1))
''');
        final loaded = await Process.run(
          '/bin/bash',
          [launcher.path, 'literal argument'],
          environment: {'HOME': root.path, 'BASHRC_LOADS': '0'},
        );
        expect(loaded.exitCode, 0, reason: '${loaded.stderr}');
        expect(
          loaded.stdout,
          contains(
            'CONFIG=/vendor/new version/dds.xml LOADS=1 ARG=literal argument',
          ),
        );
        expect(script, isNot(contains('ros_dds_configuration.xml')));

        await bashrc.delete();
        final missing = await Process.run(
          '/bin/bash',
          [launcher.path, 'without bashrc'],
          environment: {
            'HOME': root.path,
            'FASTRTPS_DEFAULT_PROFILES_FILE': '/service/dds.xml',
            'BASHRC_LOADS': '0',
          },
        );
        expect(missing.exitCode, 0, reason: '${missing.stderr}');
        expect(
          missing.stdout,
          contains('CONFIG=/service/dds.xml LOADS=0 ARG=without bashrc'),
        );
      } finally {
        await root.delete(recursive: true);
      }
    },
  );

  test('installer script is valid bash and excludes credentials', () async {
    const config = RobotSshConfig(
      username: 'robot',
      password: 'secret-123',
      rosDistro: 'humble',
      workspaceSetup: "/home/robot/a 'workspace/install/setup.bash",
      domainId: 42,
    );
    final script = buildRosbridgeInstallScript(config, 9091);
    final process = await Process.start('/bin/bash', ['-n']);
    process.stdin.write(script);
    await process.stdin.close();
    final stderr = await process.stderr.toList();
    expect(await process.exitCode, 0, reason: '$stderr');
    expect(script, isNot(contains(config.password)));
    expect(script, contains('bridge_port=9091'));
    expect(script, contains('domain_id=42'));
    expect(script, contains('systemctl enable primebot-rosbridge.service'));
    expect(script, contains('systemctl restart primebot-rosbridge.service'));
    expect(script, contains('journalctl -u primebot-rosbridge.service'));
  });

  test('shell quoting keeps setup paths as literal arguments', () async {
    const path = "/home/robot/\$(touch unwanted) ' path";
    final result = await Process.run('/bin/bash', [
      '-c',
      'printf %s ${shellQuote(path)}',
    ]);
    expect(result.exitCode, 0);
    expect(result.stdout, path);
  });

  test('invalid port, distro, domain and setup paths are rejected', () {
    const config = RobotSshConfig(username: 'robot', password: 'secret');
    expect(() => buildRosbridgeInstallScript(config, 0), throwsArgumentError);
    expect(
      () => buildRosbridgeInstallScript(
        const RobotSshConfig(
          username: 'robot',
          password: 'secret',
          rosDistro: 'humble; exit',
        ),
        9090,
      ),
      throwsArgumentError,
    );
    expect(
      () => buildRosbridgeInstallScript(
        const RobotSshConfig(
          username: 'robot',
          password: 'secret',
          domainId: 233,
        ),
        9090,
      ),
      throwsArgumentError,
    );
    expect(
      () => buildRosbridgeInstallScript(
        const RobotSshConfig(
          username: 'robot',
          password: 'secret',
          workspaceSetup: '~/ws/setup.bash',
        ),
        9090,
      ),
      throwsArgumentError,
    );
  });

  for (final scenario in [
    (
      name: 'IPv4 ROS bridge is reused',
      ipv6: false,
      command: [
        '/usr/bin/python3',
        '/opt/ros/humble/lib/rosbridge_server/rosbridge_websocket',
      ],
      port: 9090,
      expected: 10,
    ),
    (
      name: 'IPv6 ROS bridge is reused',
      ipv6: true,
      command: [
        '/usr/bin/python3',
        '-m',
        'rosbridge_server.rosbridge_websocket',
      ],
      port: 9090,
      expected: 10,
    ),
    (
      name: 'another listener is rejected',
      ipv6: false,
      command: ['/usr/bin/python3', '-m', 'http.server', '9090'],
      port: 9090,
      expected: 20,
    ),
    (
      name: 'unrelated program with a bridge argument is rejected',
      ipv6: false,
      command: ['/usr/bin/nginx', 'rosbridge_websocket'],
      port: 9090,
      expected: 20,
    ),
    (
      name: 'custom free port ignores a 9090 listener',
      ipv6: false,
      command: ['/usr/bin/nginx'],
      port: 9091,
      expected: 0,
    ),
  ]) {
    test(scenario.name, () async {
      final root = await Directory.systemTemp.createTemp(
        'primebot-port-probe-',
      );
      try {
        await Directory('${root.path}/net').create();
        const row =
            '0: 00000000:2382 00000000:0000 0A 00000000:00000000 00:00000000 00000000 0 0 12345 1\n';
        await File(
          '${root.path}/net/tcp',
        ).writeAsString('header\n${scenario.ipv6 ? '' : row}');
        await File('${root.path}/net/tcp6').writeAsString(
          'header\n${scenario.ipv6 ? row.replaceAll('00000000:', '00000000000000000000000000000000:') : ''}',
        );
        await Directory('${root.path}/123/fd').create(recursive: true);
        await Link('${root.path}/123/fd/5').create('socket:[12345]');
        await File(
          '${root.path}/123/cmdline',
        ).writeAsBytes(utf8.encode('${scenario.command.join('\x00')}\x00'));
        final result = await Process.run('python3', [
          '-c',
          rosbridgePortProbe,
          '${scenario.port}',
          root.path,
        ]);
        expect(
          result.exitCode,
          scenario.expected,
          reason: '${result.stdout}\n${result.stderr}',
        );
        if (scenario.expected == 10) {
          expect(result.stdout, contains('跳过重复安装和启动'));
          const config = RobotSshConfig(username: 'robot', password: 'secret');
          final script = buildRosbridgeInstallScript(config, scenario.port);
          // Execute the complete preflight but prohibit all later mutations.
          final preflight = script
              .substring(0, script.indexOf('command -v apt-get'))
              .replaceFirst(
                'python3 - "\$bridge_port"',
                'python3 - "\$bridge_port" ${shellQuote(root.path)}',
              );
          final shell = await Process.run('/bin/bash', [
            '-c',
            'systemctl() { return 1; }\n$preflight\necho SHOULD_NOT_INSTALL; exit 99',
          ]);
          expect(shell.exitCode, 0, reason: '${shell.stdout}\n${shell.stderr}');
          expect(shell.stdout, contains('ROSBRIDGE_READY reused=true'));
          expect(shell.stdout, isNot(contains('SHOULD_NOT_INSTALL')));
        }
      } finally {
        await root.delete(recursive: true);
      }
    });
  }
  test(
    'running managed bridge proceeds to environment repair instead of early reuse',
    () async {
      const config = RobotSshConfig(username: 'robot', password: 'secret');
      final script = buildRosbridgeInstallScript(config, 9090);
      final caseStart = script.indexOf(r'case "$port_status" in');
      final caseEnd = script.indexOf('command -v apt-get');
      final branch = script.substring(caseStart, caseEnd);
      final result = await Process.run('/bin/bash', [
        '-c',
        r"""
set -e
port_status=10
bridge_port=9090
fail() { exit 98; }
systemctl() {
  case "$1" in
    is-active) return 0 ;;
    show) case "$3" in ExecStart) echo '/bin/bash /var/lib/primebot-rosbridge/start.sh' ;; MainPID) echo 123 ;; esac ;;
  esac
}
python3() { cat >/dev/null; return 0; }
""" +
            branch +
            '\necho CHECK_ENVIRONMENT',
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
      expect(result.stdout, contains('CHECK_ENVIRONMENT'));
      expect(result.stdout, isNot(contains('ROSBRIDGE_READY reused=true')));
      expect(
        script,
        contains('cmp -s /var/lib/primebot-rosbridge/start.sh.pending'),
      );
      expect(script, contains(r'"$launcher_changed" = false'));
      expect(script, contains(r'if [ -n "$workspace_setup" ]; then printf'));
    },
  );

  test(
    'existing package and managed service skip apt and unit creation',
    () async {
      const config = RobotSshConfig(username: 'robot', password: 'secret');
      final script = buildRosbridgeInstallScript(config, 9090);
      final checks = script.substring(
        script.indexOf('service_exists=false'),
        script.indexOf('install -d -m 755'),
      );
      final result = await Process.run('/bin/bash', [
        '-c',
        r"""
set -e
distro=humble
fail() { echo "ERROR: $*" >&2; exit 1; }
systemctl() {
  case "$1" in
    cat) return 0 ;;
    show) echo 'path=/bin/bash argv[]=/bin/bash /var/lib/primebot-rosbridge/start.sh' ;;
    *) echo UNEXPECTED_SERVICE_CHANGE; return 99 ;;
  esac
}
dpkg-query() { printf 'install ok installed'; }
apt-get() { echo UNEXPECTED_APT; return 99; }
""" +
            checks,
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
      expect(result.stdout, contains('服务已存在，复用现有服务'));
      expect(result.stdout, contains('软件包已安装，跳过重复安装'));
      expect(result.stdout, isNot(contains('UNEXPECTED')));
      final unitCreation = script.substring(
        script.indexOf(r'if [ "$service_exists" = false ]; then'),
        script.indexOf('systemctl enable primebot-rosbridge.service'),
      );
      final reuseUnit = await Process.run('/bin/bash', [
        '-c',
        'set -e\nservice_exists=true\nsystemctl() { echo UNEXPECTED_SERVICE_CHANGE; return 99; }\n$unitCreation\necho REUSED_UNIT',
      ]);
      expect(
        reuseUnit.exitCode,
        0,
        reason: '${reuseUnit.stdout}\n${reuseUnit.stderr}',
      );
      expect(reuseUnit.stdout, contains('REUSED_UNIT'));
      expect(reuseUnit.stdout, isNot(contains('UNEXPECTED')));
    },
  );
}
