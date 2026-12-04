import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:ros_flutter_gui_app/service/hal_config_script.dart';
import 'package:ros_flutter_gui_app/service/robot_preflight_service.dart';
import 'package:ros_flutter_gui_app/service/ssh_config.dart';

const _configuration = '''# preserve this comment
channels:
  - topic_name: /other/topic
    enable_backends: [ros2]
  - topic_name: /aima/hal/joint/state
    enable_backends:
      - iceoryx # existing transport
    queue_size: 20
  - topic_name: /last/topic
    enable_backends: [iceoryx]
''';

Future<ProcessResult> _python(
  String driver,
  List<String> args,
) => Process.run('python3', [
  '-c',
  "ns={'__name__':'primebot_test'}\nexec(${jsonEncode(halConfigurationPython)}, ns)\n$driver",
  ...args,
]);

Future<Directory> _robot(String text) async {
  final root = await Directory.systemTemp.createTemp('primebot-hal-');
  await Directory('${root.path}/data/info').create(recursive: true);
  await File('${root.path}/data/info/hardware_version').writeAsString('v2d0\n');
  await File('${root.path}/data/info/series').writeAsString('Q1\n');
  await Directory(
    '${root.path}/software/device_manager/bin/cfg',
  ).create(recursive: true);
  await File(
    '${root.path}/software/device_manager/bin/cfg/q1_v2d0_config.yaml',
  ).writeAsString(text);
  return root;
}

void main() {
  for (final platform in [
    ('Q1', 'v2d1', 'q1_v2d0_config.yaml'),
    ('T1', 'v2d1', 't1_v2d0_config.yaml'),
    ('T1', 'v2d2', 't1_v2d0_config.yaml'),
  ]) {
    test(
      'launcher mapping resolves ${platform.$1}:${platform.$2} to ${platform.$3}',
      () async {
        final root = await _robot(_configuration);
        try {
          await File(
            '${root.path}/data/info/series',
          ).writeAsString(platform.$1);
          await File(
            '${root.path}/data/info/hardware_version',
          ).writeAsString(platform.$2);
          await File(
            '${root.path}/software/device_manager/bin/cfg/${platform.$3}',
          ).writeAsString(_configuration);
          await File(
            '${root.path}/software/device_manager/bin/em_run.sh',
          ).writeAsString('''#!/bin/bash
declare -rA CFG_MAP=(
  ["${platform.$1}:${platform.$2}"]="./cfg/${platform.$3}"
)
exit 99
''');
          final result = await _python(
            '''
import pathlib, sys
root=pathlib.Path(sys.argv[1])
report=ns['inspect_hal'](root)
plan=report['plans'][0]
assert plan['path'].endswith(sys.argv[2])
assert 'CFG_MAP['+report['robot_series']+':'+report['hardware_version']+']' in plan['config_source']
result=ns['apply_hal'](plan['path'],plan['digest'],plan['updated_digest'],report['hardware_version'],report['robot_series'],root)
assert result['changed']
assert not ns['inspect_hal'](root)['plans'][0]['changed']
''',
            [root.path, platform.$3],
          );
          expect(result.exitCode, 0, reason: '${result.stderr}');
        } finally {
          await root.delete(recursive: true);
        }
      },
    );
  }

  test(
    'changed or ambiguous launcher mappings block configuration writes',
    () async {
      final root = await _robot(_configuration);
      try {
        await File('${root.path}/data/info/series').writeAsString('T1');
        await File(
          '${root.path}/data/info/hardware_version',
        ).writeAsString('v2d1');
        for (final name in ['t1_v2d0_config.yaml', 't1_v1d5_config.yaml']) {
          await File(
            '${root.path}/software/device_manager/bin/cfg/$name',
          ).writeAsString(_configuration);
        }
        final result = await _python(
          '''
import pathlib, sys
root=pathlib.Path(sys.argv[1])
launcher=root/'software/device_manager/bin/em_run.sh'
def mapping(name): return 'declare -rA CFG_MAP=(\\n  ["T1:v2d1"]="./cfg/'+name+'"\\n)\\n'
launcher.write_text(mapping('t1_v2d0_config.yaml'))
report=ns['inspect_hal'](root)
plan=report['plans'][0]
original=pathlib.Path(plan['path']).read_bytes()
launcher.write_text(mapping('t1_v1d5_config.yaml'))
try:
 ns['apply_hal'](plan['path'],plan['digest'],plan['updated_digest'],report['hardware_version'],report['robot_series'],root)
 raise AssertionError('changed launcher mapping was ignored')
except ValueError: pass
assert pathlib.Path(plan['path']).read_bytes()==original
assert not list(pathlib.Path(plan['path']).parent.glob('*.bak'))
launcher.write_text('declare -rA CFG_MAP=(\\n ["T1:v2d1"]="./cfg/t1_v2d0_config.yaml"\\n ["T1:v2d1"]="./cfg/t1_v1d5_config.yaml"\\n)\\n')
try:
 ns['inspect_hal'](root)
 raise AssertionError('ambiguous mapping was accepted')
except ValueError: pass
launcher.write_text(mapping('t1_v2d0_config.yaml'))
(root/'data/info/hardware_version').write_text('v2d9')
(root/'software/device_manager/bin/cfg/t1_v2d9_config.yaml').write_bytes(original)
try:
 ns['inspect_hal'](root)
 raise AssertionError('unmapped minor version was guessed')
except ValueError: pass
''',
          [root.path],
        );
        expect(result.exitCode, 0, reason: '${result.stderr}');
      } finally {
        await root.delete(recursive: true);
      }
    },
  );

  test(
    'robot placeholder syntax produces an explicit topic-only preview and backup',
    () async {
      const original = r'''channels:
    - topic_name: /other/topic
      enable_backends:
      - ${TOPIC_ENABLE_BACKENDS}
    - topic_name: /aima/hal/joint/state
      enable_backends:
      - ${TOPIC_ENABLE_BACKENDS}
    - topic_name: /aima/hal/motor/state
      enable_backends:
      - ros2
''';
      final root = await _robot(original);
      try {
        final result = await _python(
          r'''
import pathlib, sys
root=pathlib.Path(sys.argv[1])
report=ns['inspect_hal'](root)
plan=report['plans'][0]
path=pathlib.Path(plan['path'])
original=path.read_bytes()
assert plan['replaced_placeholders']==['${TOPIC_ENABLE_BACKENDS}']
assert '- iceoryx' in plan['after'] and '- ros2' in plan['after']
assert '${TOPIC_ENABLE_BACKENDS}' not in plan['after']
assert path.read_bytes()==original
result=ns['apply_hal'](str(path),plan['digest'],plan['updated_digest'],report['hardware_version'],report['robot_series'],root)
assert pathlib.Path(result['backup']).read_bytes()==original
expected=original.replace(b'topic_name: /aima/hal/joint/state\n      enable_backends:\n      - ${TOPIC_ENABLE_BACKENDS}', b'topic_name: /aima/hal/joint/state\n      enable_backends:\n      - iceoryx\n      - ros2')
assert path.read_bytes()==expected
assert path.read_text().count('${TOPIC_ENABLE_BACKENDS}')==1
assert not ns['inspect_hal'](root)['plans'][0]['changed']
''',
          [root.path],
        );
        expect(result.exitCode, 0, reason: '${result.stderr}');
      } finally {
        await root.delete(recursive: true);
      }
    },
  );

  test(
    'placeholder handling preserves explicit backends and comments without duplicates',
    () async {
      final result = await _python(r'''
plan, updated=ns['draft'](b'- topic_name: /aima/hal/joint/state\n  enable_backends:\n  - ${TOPIC_ENABLE_BACKENDS} # shared default\n  - iceoryx # keep\n  - custom\n')
second, _=ns['draft'](updated)
assert sorted(second['backends'])==['custom','iceoryx','ros2']
assert '# shared default' in updated.decode() and '# keep' in updated.decode()
assert not second['changed']
plan, updated=ns['draft'](b'- topic_name: /aima/hal/joint/state\n  enable_backends: ["${TOPIC_ENABLE_BACKENDS}", custom]\n')
assert plan['replaced_placeholders']==['${TOPIC_ENABLE_BACKENDS}']
assert ns['draft'](updated)[0]['backends']==['custom','iceoryx','ros2']
''', []);
      expect(result.exitCode, 0, reason: '${result.stderr}');
    },
  );

  test(
    'inspection is read-only; apply backs up and changes only the topic',
    () async {
      final root = await _robot(_configuration);
      try {
        const driver = '''
import pathlib, sys, json
root=pathlib.Path(sys.argv[1])
report=ns['inspect_hal'](root)
plan=report['plans'][0]
path=pathlib.Path(plan['path'])
original=path.read_bytes()
assert b'- ros2' not in plan['before'].encode()
assert '- ros2' in plan['after']
assert path.read_bytes()==original
assert not list(path.parent.glob('*.bak'))
result=ns['apply_hal'](str(path), plan['digest'], plan['updated_digest'], report['hardware_version'], report['robot_series'], root)
assert result['changed']
assert pathlib.Path(result['backup']).read_bytes()==original
expected=original.replace(b'      - iceoryx # existing transport\\n', b'      - iceoryx # existing transport\\n      - ros2\\n')
assert path.read_bytes()==expected
second=ns['inspect_hal'](root)['plans'][0]
assert not second['changed']
print(json.dumps(result))
''';
        final result = await _python(driver, [root.path]);
        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(result.stdout, contains('.bak'));
      } finally {
        await root.delete(recursive: true);
      }
    },
  );

  for (final entry in [
    (
      'inline retains extra backend',
      '- topic_name: /aima/hal/joint/state\n  enable_backends: [custom, iceoryx]\n',
      ['custom', 'iceoryx', 'ros2'],
    ),
    (
      'quoted topic and missing backends',
      '- topic_name: "/aima/hal/joint/state"\n  queue_size: 10\n',
      ['iceoryx', 'ros2'],
    ),
    (
      'indentless sequence',
      '- topic_name: /aima/hal/joint/state\n  enable_backends:\n  - iceoryx\n  queue_size: 10\n',
      ['iceoryx', 'ros2'],
    ),
    (
      'CRLF preserved',
      '- topic_name: /aima/hal/joint/state\r\n  enable_backends: [iceoryx]\r\n',
      ['iceoryx', 'ros2'],
    ),
  ]) {
    test(entry.$1, () async {
      final result = await _python(
        '''
import json, sys
plan, updated=ns['draft'](sys.argv[1].encode())
second, _=ns['draft'](updated)
assert not second['changed']
print(json.dumps(dict(before=plan['before'], after=plan['after'], backends=second['backends'])))
''',
        [entry.$2],
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final data = jsonDecode(result.stdout as String);
      expect(data['backends'], entry.$3);
      if (entry.$1.startsWith('CRLF')) {
        expect(
          (data['after'] as String).replaceAll('\r\n', ''),
          isNot(contains('\n')),
        );
      }
    });
  }

  for (final text in [
    'notes: |\n  - topic_name: /aima/hal/joint/state\n    enable_backends: [iceoryx]\n',
    '- topic_name: /aima/hal/joint/state\n  <<: *defaults\n',
    '- topic_name: /aima/hal/joint/state\n  enable_backends: *shared\n',
    '- topic_name: /aima/hal/joint/state\n  "enable_backends": [iceoryx]\n',
    '- topic_name: /aima/hal/joint/state\n  enable_backends: [iceoryx]\n  enable_backends: [other]\n',
    '- topic_name: /aima/hal/joint/state\n- topic_name: /aima/hal/joint/state\n',
  ]) {
    test('rejects ambiguous or unsupported YAML ${text.hashCode}', () async {
      final result = await _python(
        "import sys\nns['draft'](sys.argv[1].encode())",
        [text],
      );
      expect(result.exitCode, isNot(0));
    });
  }

  test(
    'changed file or hardware blocks writes after preview confirmation',
    () async {
      final root = await _robot(_configuration);
      try {
        final result = await _python(
          '''
import pathlib, sys
root=pathlib.Path(sys.argv[1])
report=ns['inspect_hal'](root)
plan=report['plans'][0]
path=pathlib.Path(plan['path'])
original=path.read_bytes()
path.write_bytes(original+b'# changed outside the app\\n')
try:
 ns['apply_hal'](str(path),plan['digest'],plan['updated_digest'],report['hardware_version'],report['robot_series'],root)
 raise AssertionError('stale file was overwritten')
except ValueError as error:
 assert 'changed since inspection' in str(error)
assert path.read_bytes()==original+b'# changed outside the app\\n'
assert not list(path.parent.glob('*.bak'))
path.write_bytes(original)
(root/'data/info/hardware_version').write_text('v3d0')
try:
 ns['apply_hal'](str(path),plan['digest'],plan['updated_digest'],report['hardware_version'],report['robot_series'],root)
 raise AssertionError('wrong hardware was changed')
except ValueError as error:
 assert 'Hardware version changed' in str(error)
assert path.read_bytes()==original
''',
          [root.path],
        );
        expect(result.exitCode, 0, reason: '${result.stderr}');
      } finally {
        await root.delete(recursive: true);
      }
    },
  );

  test('matching file list does not guess between Q1 and T1', () async {
    final root = await _robot(_configuration);
    try {
      await File(
        '${root.path}/software/device_manager/bin/cfg/t1_v2d0_config.yaml',
      ).writeAsString(_configuration);
      await File(
        '${root.path}/software/device_manager/bin/cfg/q1_variant_v2d0_config.yaml',
      ).writeAsString(_configuration);
      await File(
        '${root.path}/software/device_manager/bin/cfg/q1_v3d0_config.yaml',
      ).writeAsString(_configuration);
      final result = await _python(
        "import sys, pathlib, json\nprint(json.dumps(ns['inspect_hal'](pathlib.Path(sys.argv[1]))))",
        [root.path],
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final data = jsonDecode(result.stdout as String);
      expect(data['plans'], hasLength(2));
      expect((result.stdout as String), isNot(contains('v3d0_config')));
      expect((result.stdout as String), isNot(contains('t1_v2d0_config')));
    } finally {
      await root.delete(recursive: true);
    }
  });

  test(
    'remote scripts are valid bash, read-only probes do not install, and credentials stay out',
    () async {
      const config = RobotSshConfig(
        username: 'robot',
        password: 'private-secret',
        rosDistro: 'humble',
      );
      final scripts = [
        buildHalInspectScript(),
        buildHalApplyScript(
          path: '/robot/config',
          digest: 'abc',
          updatedDigest: 'def',
          hardwareVersion: 'v2d0',
          series: 'Q1',
        ),
        buildBridgeInspectionScript(config),
      ];
      for (final script in scripts) {
        final process = await Process.start('/bin/bash', ['-n']);
        process.stdin.write(script);
        await process.stdin.close();
        final errors = await process.stderr.toList();
        expect(await process.exitCode, 0, reason: '$errors');
        expect(script, isNot(contains(config.password)));
        expect(script, isNot(contains('sudoPassword')));
        expect(script, isNot(contains('systemctl reboot')));
      }
      expect(buildBridgeInspectionScript(config), isNot(contains('apt-get')));
    },
  );

  for (final series in ['T1', 'QD1', 'q1']) {
    test(
      'series file $series matches only its lowercase configuration prefix',
      () async {
        final root = await _robot(_configuration);
        try {
          await File(
            '${root.path}/data/info/series',
          ).writeAsString('$series\n');
          final prefix = series.toLowerCase();
          await File(
            '${root.path}/software/device_manager/bin/cfg/${prefix}_v2d0_config.yaml',
          ).writeAsString(_configuration);
          final result = await _python(
            "import sys, pathlib, json\nprint(json.dumps(ns['inspect_hal'](pathlib.Path(sys.argv[1]))))",
            [root.path],
          );
          expect(result.exitCode, 0, reason: '${result.stderr}');
          final data = jsonDecode(result.stdout as String);
          expect(data['robot_series'], series.toUpperCase());
          expect(data['plans'], hasLength(1));
          expect(
            data['plans'][0]['path'],
            endsWith('${prefix}_v2d0_config.yaml'),
          );
        } finally {
          await root.delete(recursive: true);
        }
      },
    );
  }

  test(
    'missing or changed series cannot modify a previously inspected file',
    () async {
      final root = await _robot(_configuration);
      try {
        final result = await _python(
          '''
import pathlib, sys
root=pathlib.Path(sys.argv[1])
report=ns['inspect_hal'](root)
plan=report['plans'][0]
path=pathlib.Path(plan['path'])
original=path.read_bytes()
(root/'data/info/series').write_text('T1')
try:
 ns['apply_hal'](str(path),plan['digest'],plan['updated_digest'],report['hardware_version'],report['robot_series'],root)
 raise AssertionError('series mismatch was not rejected')
except ValueError as error:
 assert 'Robot series changed' in str(error)
assert path.read_bytes()==original
assert not list(path.parent.glob('*.bak'))
(root/'data/info/series').unlink()
try:
 ns['inspect_hal'](root)
 raise AssertionError('missing series was guessed')
except FileNotFoundError: pass
''',
          [root.path],
        );
        expect(result.exitCode, 0, reason: '${result.stderr}');
      } finally {
        await root.delete(recursive: true);
      }
    },
  );
}
