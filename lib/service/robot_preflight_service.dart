import 'dart:convert';
import 'hal_config_script.dart';
import 'robot_ssh_executor.dart';
import 'rosbridge_install_script.dart';
import 'ssh_config.dart';

class BridgeInspection {
  const BridgeInspection({required this.installed, required this.detail});
  final bool? installed;
  final String detail;
}

class HalConfigurationPlan {
  const HalConfigurationPlan({
    required this.path,
    required this.hardwareVersion,
    required this.series,
    required this.digest,
    required this.updatedDigest,
    required this.before,
    required this.after,
    required this.changed,
    required this.additions,
    this.replacedPlaceholders = const [],
    this.startLine = 1,
    this.configSource = '',
  });
  final String path,
      hardwareVersion,
      series,
      digest,
      updatedDigest,
      before,
      after;
  final bool changed;
  final List<String> additions;
  final List<String> replacedPlaceholders;
  final int startLine;
  final String configSource;
}

class HalInspection {
  const HalInspection(
    this.hardwareVersion,
    this.plans,
    this.errors, {
    required this.series,
    this.rollbackAvailable = false,
    this.batchId,
    this.rollbackError = '',
  });
  final String hardwareVersion;
  final String series;
  final List<HalConfigurationPlan> plans;
  final List<String> errors;
  final bool rollbackAvailable;
  final String? batchId;
  final String rollbackError;
}

class HalChangedFile {
  const HalChangedFile(this.path, this.backup);
  final String path, backup;
}

class HalApplyResult {
  const HalApplyResult({
    required this.changed,
    this.backup,
    this.files = const [],
    this.batchId,
    this.manifest,
  });
  final bool changed;
  final String? backup;
  final List<HalChangedFile> files;
  final String? batchId;
  final String? manifest;
}

String buildBridgeInspectionScript(RobotSshConfig config) {
  // Reuse the installer's validation, without executing its installation script.
  buildRosbridgeInstallScript(config, 9090);
  return '''
set -eo pipefail
requested_distro=${shellQuote(config.rosDistro)}
workspace_setup=${shellQuote(config.workspaceSetup)}
'''
      r'''
if [ -z "$requested_distro" ]; then
  requested_distro="${ROS_DISTRO:-}"
fi
if [ -z "$requested_distro" ]; then
  setups=(/opt/ros/*/setup.bash)
  if [ "${#setups[@]}" -eq 1 ] && [ -f "${setups[0]}" ]; then
    requested_distro=$(basename "$(dirname "${setups[0]}")")
  fi
fi
if [ -z "$requested_distro" ] || [ ! -f "/opt/ros/$requested_distro/setup.bash" ]; then
  echo 'PRIMEBOT_CHECK_JSON:{"installed":null,"detail":"ROS environment not found; set the ROS distribution in SSH settings."}'
  exit 0
fi
source "/opt/ros/$requested_distro/setup.bash"
if [ -n "$workspace_setup" ] && [ -f "$workspace_setup" ]; then source "$workspace_setup"; fi
python3 - <<'PRIMEBOT_BRIDGE_PY'
import json, subprocess
try:
    result = subprocess.run(['ros2', 'pkg', 'prefix', 'rosbridge_server'], capture_output=True, text=True, timeout=8)
    if result.returncode == 0:
        state = dict(installed=True, detail='rosbridge_server: ' + result.stdout.strip())
    elif 'package not found' in (result.stdout + result.stderr).lower():
        state = dict(installed=False, detail='rosbridge_server is not installed in the selected ROS environment.')
    else:
        state = dict(installed=None, detail='Could not inspect rosbridge_server: ' + (result.stderr + result.stdout).strip()[:1000])
except (OSError, subprocess.TimeoutExpired) as error:
    state = dict(installed=None, detail='ROS inspection failed: ' + str(error))
print('PRIMEBOT_CHECK_JSON:' + json.dumps(state))
PRIMEBOT_BRIDGE_PY
''';
}

class RobotPreflightService {
  RobotPreflightService({RobotSshExecutor? executor})
    : _executor = executor ?? RobotSshExecutor();
  final RobotSshExecutor _executor;

  Map<String, dynamic> _decode(SshScriptResult result) {
    const prefix = 'PRIMEBOT_CHECK_JSON:';
    final lines = const LineSplitter().convert(result.stdout);
    final line = lines.where((line) => line.startsWith(prefix)).lastOrNull;
    if (line == null) {
      throw StateError(
        result.stderr.trim().isNotEmpty
            ? result.stderr.trim().substring(
                0,
                result.stderr.trim().length.clamp(0, 1200),
              )
            : 'SSH inspection failed (exit ${result.exitCode}).',
      );
    }
    final data = Map<String, dynamic>.from(
      jsonDecode(line.substring(prefix.length)) as Map,
    );
    if (data['error'] != null) throw StateError(data['error'].toString());
    if (result.exitCode != 0)
      throw StateError('SSH operation failed (exit ${result.exitCode}).');
    return data;
  }

  Future<BridgeInspection> inspectBridge({
    required String host,
    required RobotSshConfig config,
    required Future<bool> Function(String) verifyHost,
  }) async {
    final data = _decode(
      await _executor.run(
        host: host,
        config: config,
        verifyHost: verifyHost,
        script: buildBridgeInspectionScript(config),
      ),
    );
    return BridgeInspection(
      installed: data['installed'] as bool?,
      detail: data['detail'] as String,
    );
  }

  Future<HalInspection> inspectHal({
    required String host,
    required RobotSshConfig config,
    required Future<bool> Function(String) verifyHost,
  }) async {
    final data = _decode(
      await _executor.run(
        host: host,
        config: config,
        verifyHost: verifyHost,
        script: buildHalInspectScript(),
        sudo: true,
      ),
    );
    return _inspection(data);
  }

  HalInspection _inspection(Map<String, dynamic> data) {
    final version = data['hardware_version'] as String;
    final plans = <HalConfigurationPlan>[], errors = <String>[];
    for (final item in data['plans'] as List) {
      if (item['error'] != null) {
        errors.add('${item['path']}: ${item['error']}');
        continue;
      }
      plans.add(
        HalConfigurationPlan(
          path: item['path'] as String,
          hardwareVersion: version,
          series: data['robot_series'] as String,
          digest: item['digest'] as String,
          updatedDigest: item['updated_digest'] as String,
          before: item['before'] as String,
          after: item['after'] as String,
          changed: item['changed'] as bool,
          additions: (item['additions'] as List).cast<String>(),
          replacedPlaceholders:
              (item['replaced_placeholders'] as List? ?? const [])
                  .cast<String>(),
          startLine: item['start_line'] as int? ?? 1,
          configSource: item['config_source'] as String? ?? '',
        ),
      );
    }
    return HalInspection(
      version,
      plans,
      errors,
      series: data['robot_series'] as String,
      rollbackAvailable: data['rollback_available'] as bool? ?? false,
      batchId:
          data['batch_id'] as String? ?? data['rollback_batch_id'] as String?,
      rollbackError: data['rollback_error'] as String? ?? '',
    );
  }

  Future<HalApplyResult> applyHal({
    required String host,
    required RobotSshConfig config,
    required HalConfigurationPlan plan,
    required Future<bool> Function(String) verifyHost,
  }) async {
    final data = _decode(
      await _executor.run(
        host: host,
        config: config,
        verifyHost: verifyHost,
        sudo: true,
        script: buildHalApplyScript(
          path: plan.path,
          digest: plan.digest,
          updatedDigest: plan.updatedDigest,
          hardwareVersion: plan.hardwareVersion,
          series: plan.series,
        ),
      ),
    );
    return HalApplyResult(
      changed: data['changed'] as bool,
      backup: data['backup'] as String?,
    );
  }

  Future<HalInspection?> inspectRollback({
    required String host,
    required RobotSshConfig config,
    required Future<bool> Function(String) verifyHost,
  }) async {
    final data = _decode(
      await _executor.run(
        host: host,
        config: config,
        verifyHost: verifyHost,
        sudo: true,
        script: buildHalRollbackInspectScript(),
      ),
    );
    return data['available'] == true ? _inspection(data) : null;
  }

  Map<String, dynamic> _batchPayload(HalInspection inspection) => {
    'series': inspection.series,
    'hardware_version': inspection.hardwareVersion,
    if (inspection.batchId != null) 'batch_id': inspection.batchId,
    'plans': [
      for (final plan in inspection.plans)
        {
          'path': plan.path,
          'digest': plan.digest,
          'updated_digest': plan.updatedDigest,
        },
    ],
  };

  Future<HalApplyResult> applyBatch({
    required String host,
    required RobotSshConfig config,
    required HalInspection inspection,
    required Future<bool> Function(String) verifyHost,
    bool rollback = false,
  }) async {
    final data = _decode(
      await _executor.run(
        host: host,
        config: config,
        verifyHost: verifyHost,
        sudo: true,
        script: buildHalBatchScript(
          rollback ? 'rollback-batch' : 'apply-batch',
          _batchPayload(inspection),
        ),
      ),
    );
    return HalApplyResult(
      changed: data['changed'] as bool,
      batchId: data['batch_id'] as String?,
      manifest: data['manifest'] as String?,
      files: [
        for (final file in data['files'] as List)
          HalChangedFile(file['path'] as String, file['backup'] as String),
      ],
    );
  }

  void dispose() => _executor.dispose();
}
