import 'dart:async';
import 'package:flutter/material.dart';
import '../service/robot_preflight_service.dart';
import '../service/ssh_config.dart';
import 'hal_config_diff.dart';
import 'robot_scene_loading.dart';

class HalConfigurationPage extends StatefulWidget {
  const HalConfigurationPage({
    super.key,
    required this.host,
    required this.service,
    required this.sshStore,
    required this.configureSsh,
    required this.verifyHost,
    this.onChanged,
  });
  final String host;
  final RobotPreflightService service;
  final RobotSshConfigStore sshStore;
  final Future<RobotSshConfig?> Function(String host) configureSsh;
  final Future<bool> Function(String host, int port, String fingerprint)
  verifyHost;
  final Future<void> Function()? onChanged;
  @override
  State<HalConfigurationPage> createState() => _HalConfigurationPageState();
}

class _HalConfigurationPageState extends State<HalConfigurationPage> {
  RobotSshConfig? _ssh;
  HalInspection? _inspection;
  HalApplyResult? _lastResult;
  bool _busy = false, _rollback = false, _leaving = false;
  bool _loadingRollback = false;
  String? _error, _notice;
  String t(String zh, String en) =>
      Localizations.localeOf(context).languageCode == 'zh' ? zh : en;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_load()));
  }

  Future<bool> _verify(String fingerprint) =>
      widget.verifyHost(widget.host, _ssh!.port, fingerprint);
  Future<bool> _credentials() async {
    _ssh ??= await widget.sshStore.load();
    if (!mounted) return false;
    if (_ssh?.isValid != true) _ssh = await widget.configureSsh(widget.host);
    return mounted && _ssh?.isValid == true;
  }

  Future<void> _load({bool rollback = false, bool editSsh = false}) async {
    if (_busy || _leaving) return;
    setState(() {
      _busy = true;
      _loadingRollback = rollback;
      _error = null;
    });
    try {
      if (editSsh) {
        final config = await widget.configureSsh(widget.host);
        if (!mounted || config == null) return;
        _ssh = config;
      }
      if (!await _credentials()) {
        if (mounted)
          setState(
            () => _error = t('需要配置 SSH。', 'SSH configuration is required.'),
          );
        return;
      }
      final inspection = rollback
          ? await widget.service.inspectRollback(
              host: widget.host,
              config: _ssh!,
              verifyHost: _verify,
            )
          : await widget.service.inspectHal(
              host: widget.host,
              config: _ssh!,
              verifyHost: _verify,
            );
      if (!mounted) return;
      setState(() {
        _inspection = inspection;
        _rollback = rollback;
        if (rollback && inspection == null)
          _notice = t('未发现可回滚的修改备份。', 'No eligible change backup was found.');
      });
    } catch (error) {
      if (mounted)
        setState(() {
          _inspection = null;
          _error = '$error';
        });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _apply() async {
    final inspection = _inspection;
    if (_busy || inspection == null || inspection.errors.isNotEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.service.applyBatch(
        host: widget.host,
        config: _ssh!,
        inspection: inspection,
        verifyHost: _verify,
        rollback: _rollback,
      );
      if (!mounted) return;
      _lastResult = result;
      if (result.changed) await widget.onChanged?.call();
      if (!mounted) return;
      setState(() {
        _notice =
            '${_rollback ? t('已回滚', 'Restored') : t('已修改', 'Updated')} ${result.files.length} ${t('个文件', 'files')}\n'
            '${t('记录批次', 'Change batch')}: ${result.batchId ?? '-'}\n'
            '${result.manifest == null ? '' : '${t('修改清单', 'Change manifest')}: ${result.manifest}\n'}'
            '${result.files.map((file) => '${file.path}\n${t('备份', 'Backup')}: ${file.backup}').join('\n')}\n'
            '${t('请手动重启机器人使配置生效。', 'Restart the robot manually for the configuration to take effect.')}';
        _inspection = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && _error == null) await _load();
  }

  Future<void> _close() async {
    if (_busy || _leaving) return;
    setState(() => _leaving = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.pop(context, _lastResult);
  }

  @override
  Widget build(BuildContext context) {
    final inspection = _inspection;
    final changed = inspection?.plans.where((plan) => plan.changed).length ?? 0;
    return TickerMode(
      enabled: ModalRoute.isCurrentOf(context) ?? true,
      child: PopScope(
        canPop: _leaving,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) unawaited(_close());
        },
        child: Scaffold(
          key: const ValueKey('hal-configuration-page'),
          appBar: AppBar(
            leading: IconButton(
              key: const ValueKey('close-hal-configuration'),
              onPressed: _busy ? null : _close,
              icon: const Icon(Icons.arrow_back),
            ),
            title: Text(t('HAL 配置与回滚', 'HAL configuration and rollback')),
            actions: [
              IconButton(
                key: const ValueKey('hal-config-ssh-settings'),
                tooltip: t('SSH 配置', 'SSH settings'),
                onPressed: _busy ? null : () => _load(editSsh: true),
                icon: const Icon(Icons.settings_outlined),
              ),
              TextButton(
                key: const ValueKey('hal-config-rollback'),
                onPressed: _busy ? null : () => _load(rollback: true),
                child: Text(t('一键回滚', 'Rollback')),
              ),
              IconButton(
                key: const ValueKey('hal-config-refresh'),
                tooltip: t('检测全部配置', 'Inspect all configurations'),
                onPressed: _busy ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: inspection == null && _error == null && _notice == null
              ? RobotSceneLoading(
                  label: _loadingRollback
                      ? t('正在查找回滚备份…', 'Finding rollback backups…')
                      : t('正在读取 HAL 配置…', 'Loading HAL configuration…'),
                )
              : SafeArea(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 800),
                      child: ListView(
                        padding: const EdgeInsets.all(20),
                        children: [
                          Text(
                            'SSH: ${_ssh?.username ?? '-'}@${widget.host}:${_ssh?.port ?? 22}',
                          ),
                          const SizedBox(height: 8),
                          if (_busy) const LinearProgressIndicator(),
                          if (_error != null)
                            SelectableText(
                              _error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          if (_notice != null)
                            SelectableText(
                              _notice!,
                              key: const ValueKey('hal-config-result'),
                            ),
                          if (inspection != null) ...[
                            Text(
                              'series: ${inspection.series} · ${inspection.hardwareVersion}',
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _rollback
                                  ? '${t('恢复备份批次', 'Restore backup batch')}: ${inspection.batchId}'
                                  : t(
                                      '范围：全部 Q1/T1 配置，忽略硬件小版本。',
                                      'Scope: all Q1/T1 configurations, ignoring hardware minor versions.',
                                    ),
                            ),
                            Text(
                              t(
                                '每个文件仅修改 /aima/hal/joint/state。',
                                'Only /aima/hal/joint/state changes in each file.',
                              ),
                            ),
                            if (!_rollback)
                              Text(
                                t(
                                  '确认后备份到 cfg 目录，并保存修改清单。',
                                  'Confirmation creates backups and a change manifest in cfg.',
                                ),
                              ),
                            if (inspection.rollbackError.isNotEmpty)
                              SelectableText(inspection.rollbackError),
                            for (final error in inspection.errors)
                              SelectableText(error),
                            const SizedBox(height: 12),
                            for (final plan in inspection.plans)
                              Card(
                                child: ExpansionTile(
                                  key: ValueKey('hal-review-${plan.path}'),
                                  initiallyExpanded: plan.changed,
                                  title: Text(plan.path),
                                  subtitle: Text(
                                    plan.changed
                                        ? t('有修改', 'Changed')
                                        : t('无需修改', 'Unchanged'),
                                  ),
                                  childrenPadding: const EdgeInsets.all(12),
                                  children: [
                                    if (plan.replacedPlaceholders.isNotEmpty)
                                      Text(
                                        '${t('替换占位符', 'Replace placeholders')}: ${plan.replacedPlaceholders.join(', ')}',
                                      ),
                                    if (plan.configSource.isNotEmpty)
                                      Text(plan.configSource),
                                    HalConfigurationDiff(plan: plan),
                                  ],
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: FilledButton(
                key: const ValueKey('confirm-hal-changes'),
                onPressed:
                    _busy ||
                        changed == 0 ||
                        inspection?.errors.isNotEmpty != false
                    ? null
                    : _apply,
                child: Text(
                  _rollback
                      ? '${t('确认回滚', 'Confirm rollback')} $changed ${t('个文件', 'files')}'
                      : '${t('确认修改', 'Confirm changes to')} $changed ${t('个文件', 'files')}',
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
