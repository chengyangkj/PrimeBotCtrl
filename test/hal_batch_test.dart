import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:ros_flutter_gui_app/service/hal_config_script.dart';

const _source = r'''channels:
  - topic_name: /other/topic
    enable_backends:
    - ${TOPIC_ENABLE_BACKENDS}
  - topic_name: /aima/hal/joint/state
    enable_backends:
    - ${TOPIC_ENABLE_BACKENDS}
''';
Future<Directory> _fixture() async {
  final root = await Directory.systemTemp.createTemp('primebot-batch-hal-');
  await Directory('${root.path}/data/info').create(recursive: true);
  await File('${root.path}/data/info/series').writeAsString('T1');
  await File('${root.path}/data/info/hardware_version').writeAsString('v2d1');
  final cfg = Directory('${root.path}/software/device_manager/bin/cfg');
  await cfg.create(recursive: true);
  for (final name in [
    'q1_v1d0_config.yaml',
    'q1_v2d0_config.yaml',
    't1_v1d1_config.yaml',
    't1_v1d5_config.yaml',
    't1_v2d0_config.yaml',
  ]) {
    await File('${cfg.path}/$name').writeAsString(_source);
  }
  await File('${cfg.path}/camera_config.yaml').writeAsString('keep this file');
  return root;
}

Future<ProcessResult> _run(
  Directory root,
  String driver,
) => Process.run('python3', [
  '-c',
  "ns={'__name__':'test'}\nexec(${jsonEncode(halConfigurationPython)},ns)\nimport pathlib,sys,json\nroot=pathlib.Path(sys.argv[1])\n" +
      "def payload(report): return dict(series=report['robot_series'],hardware_version=report['hardware_version'],plans=report['plans'],batch_id=report.get('batch_id'))\n" +
      driver,
  root.path,
]);

void main() {
  test(
    'rollback cannot hide unrelated changes in a forged backup manifest',
    () async {
      final root = await _fixture();
      try {
        final result = await _run(root, '''
cfg=root/'software/device_manager/bin/cfg'
result=ns['apply_batch'](payload(ns['inspect_all_hal'](root)),root)
manifest=cfg/('.primebot-hal-'+result['batch_id']+'.json')
record=json.loads(manifest.read_text())
item=record['files'][0]
backup=cfg/item['backup']
forged=backup.read_bytes().replace(b'/other/topic',b'/unrelated/change')
backup.write_bytes(forged)
item['before_digest']=ns['digest'](forged)
manifest.write_text(json.dumps(record))
current={p.name:p.read_bytes() for p in cfg.glob('*_config.yaml')}
try:
 ns['rollback_inspection'](root)
 raise AssertionError('hidden unrelated change was accepted')
except ValueError as error: assert 'HAL-only changes' in str(error)
assert all((cfg/name).read_bytes()==value for name,value in current.items())
''');
        expect(result.exitCode, 0, reason: '${result.stderr}');
      } finally {
        await root.delete(recursive: true);
      }
    },
  );
  test(
    'legacy special-name backups are discovered and restored with a new audit record',
    () async {
      final root = await _fixture();
      try {
        final result = await _run(root, '''
cfg=root/'software/device_manager/bin/cfg'
path=cfg/'q1_v2d0_config.yaml'
original=path.read_bytes()
backup=cfg/(path.name+'.primebot-20260101T000000000000Z.bak')
backup.write_bytes(original)
path.write_bytes(ns['draft'](original)[1])
report=ns['rollback_inspection'](root)
assert report['available'] and len(report['plans'])==1
ns['rollback_batch'](payload(report),root)
assert path.read_bytes()==original
record=json.loads(next(cfg.glob('.primebot-hal-*.json')).read_text())
assert record['legacy'] and record['status']=='rolled_back'
assert not ns['rollback_inspection'](root)['available']
''');
        expect(result.exitCode, 0, reason: '${result.stderr}');
      } finally {
        await root.delete(recursive: true);
      }
    },
  );
  test(
    'all Q1/T1 versions have topic-only diffs, named backups and discoverable rollback',
    () async {
      final root = await _fixture();
      try {
        final result = await _run(root, r'''
cfg=root/'software/device_manager/bin/cfg'
original={p.name:p.read_bytes() for p in cfg.glob('*_config.yaml')}
report=ns['inspect_all_hal'](root)
assert len(report['plans'])==5 and not report['rollback_available']
result=ns['apply_batch'](payload(report),root)
assert result['changed'] and len(result['files'])==5
record=json.loads((cfg/('.primebot-hal-'+result['batch_id']+'.json')).read_text())
assert record['status']=='applied' and len(record['files'])==5
for item in record['files']:
 assert (cfg/item['backup']).read_bytes()==original[item['name']]
 assert '.primebot-hal-' in item['backup'] and item['backup'].endswith('.bak')
 assert (cfg/item['name']).read_text().count('${TOPIC_ENABLE_BACKENDS}')==1
assert (cfg/'camera_config.yaml').read_bytes()==original['camera_config.yaml']
second=ns['inspect_all_hal'](root)
assert second['rollback_available']
assert not ns['apply_batch'](payload(second),root)['changed']
assert len(list(cfg.glob('.primebot-hal-*.json')))==1
undo=ns['rollback_inspection'](root)
assert undo['available'] and len(undo['plans'])==5
restored=ns['rollback_batch'](payload(undo),root)
assert restored['changed'] and len(restored['files'])==5
assert all((cfg/name).read_bytes()==value for name,value in original.items())
assert json.loads((cfg/('.primebot-hal-'+result['batch_id']+'.json')).read_text())['status']=='rolled_back'
assert not ns['rollback_inspection'](root)['available']
''');
        expect(result.exitCode, 0, reason: '${result.stderr}');
      } finally {
        await root.delete(recursive: true);
      }
    },
  );

  test('manual edits block rollback before any file is restored', () async {
    final root = await _fixture();
    try {
      final result = await _run(root, '''
cfg=root/'software/device_manager/bin/cfg'
ns['apply_batch'](payload(ns['inspect_all_hal'](root)),root)
target=cfg/'t1_v2d0_config.yaml'
target.write_bytes(target.read_bytes()+b'# manual change\\n')
current={p.name:p.read_bytes() for p in cfg.glob('*_config.yaml')}
try:
 ns['rollback_inspection'](root)
 raise AssertionError('manual edit was ignored')
except ValueError as error: assert 'outside the app' in str(error)
assert all((cfg/name).read_bytes()==value for name,value in current.items())
''');
      expect(result.exitCode, 0, reason: '${result.stderr}');
    } finally {
      await root.delete(recursive: true);
    }
  });

  test('new files invalidate an already reviewed batch', () async {
    final root = await _fixture();
    try {
      final result = await _run(root, '''
cfg=root/'software/device_manager/bin/cfg'
report=ns['inspect_all_hal'](root)
(cfg/'t1_v3d0_config.yaml').write_bytes((cfg/'t1_v2d0_config.yaml').read_bytes())
try:
 ns['apply_batch'](payload(report),root)
 raise AssertionError('unreviewed file was modified')
except ValueError as error: assert 'file list changed' in str(error)
assert not list(cfg.glob('*.bak'))
assert not list(cfg.glob('.primebot-hal-*.json'))
''');
      expect(result.exitCode, 0, reason: '${result.stderr}');
    } finally {
      await root.delete(recursive: true);
    }
  });

  test(
    'a mid-batch write failure restores prior writes and keeps recovery records',
    () async {
      final root = await _fixture();
      try {
        final result = await _run(root, '''
cfg=root/'software/device_manager/bin/cfg'
original={p.name:p.read_bytes() for p in cfg.glob('*_config.yaml')}
write=ns['atomic_bytes']; calls=[0]
def fail_once(path,data,metadata=None):
 if path.suffix=='.yaml':
  calls[0]+=1
  if calls[0]==2: raise OSError('simulated disk failure')
 return write(path,data,metadata)
ns['atomic_bytes']=fail_once
try:
 ns['apply_batch'](payload(ns['inspect_all_hal'](root)),root)
 raise AssertionError('simulated write did not fail')
except ValueError as error: assert 'batch changes restored' in str(error)
assert all((cfg/name).read_bytes()==value for name,value in original.items())
assert len(list(cfg.glob('.primebot-hal-*.json')))==1
assert not ns['rollback_inspection'](root)['available']
''');
        expect(result.exitCode, 0, reason: '${result.stderr}');
      } finally {
        await root.delete(recursive: true);
      }
    },
  );
}
