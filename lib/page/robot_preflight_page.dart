import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../service/robot_preflight_service.dart';
import '../service/ssh_config.dart';
import 'hal_configuration_page.dart';

String _text(BuildContext context, String zh, String en) =>
    Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

class RobotPreflightPage extends StatefulWidget {
  const RobotPreflightPage({
    super.key,
    required this.host,
    required this.port,
    required this.service,
    required this.sshStore,
    required this.connect,
    required this.waitForHal,
    required this.configureSsh,
    required this.installBridge,
    required this.verifyHost,
    this.onApproved,
    this.onApprovalReset,
  });
  final String host;
  final int port;
  final RobotPreflightService service;
  final RobotSshConfigStore sshStore;
  final Future<bool> Function() connect, waitForHal;
  final Future<RobotSshConfig?> Function(String host) configureSsh;
  final Future<void> Function(RobotSshConfig config) installBridge;
  final Future<bool> Function(String host, int port, String fingerprint)
  verifyHost;
  final Future<void> Function(bool halSkipped)? onApproved;
  final Future<void> Function()? onApprovalReset;

  @override
  State<RobotPreflightPage> createState() => _RobotPreflightPageState();
}

class _RobotPreflightPageState extends State<RobotPreflightPage> {
  RobotSshConfig? _ssh;
  bool _working = false, _connected = false, _halLive = false;
  bool _restartRequired = false;
  bool _halSkipped = false;
  bool _finished = false;
  String _approvalNotice = '';
  bool? _bridgeInstalled;
  String _bridgeDetail = '', _halDetail = '', _operation = '';
  String t(String zh, String en) => _text(context, zh, en);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_check()));
  }

  Future<bool> _verify(
    String host,
    RobotSshConfig config,
    String fingerprint,
  ) => widget.verifyHost(host, config.port, fingerprint);

  Future<void> _check({bool editSsh = false}) async {
    if (_working || _finished) return;
    setState(() {
      _working = true;
      _operation = t('正在检测 ROS Bridge…', 'Checking ROS Bridge…');
    });
    try {
      await widget.onApprovalReset?.call();
      if (!mounted) return;
      setState(() {
        _halSkipped = false;
        _approvalNotice = '';
      });
      if (editSsh) {
        final config = await widget.configureSsh(widget.host);
        if (!mounted || config == null) return;
        _ssh = config;
      }
      final connected = await widget.connect();
      if (!mounted) return;
      setState(() {
        _connected = connected;
        _halLive = false;
        _bridgeInstalled = null;
        _bridgeDetail = connected
            ? t('ROS Bridge 可连接，服务已就绪。', 'ROS Bridge is reachable and ready.')
            : t(
                'ROS Bridge 无法连接，尚不能确定是否已安装。',
                'ROS Bridge is unreachable; installation status is not yet known.',
              );
        _halDetail = connected
            ? t(
                '正在等待 /aima/hal/joint/state 的有效反馈…',
                'Waiting for valid /aima/hal/joint/state feedback…',
              )
            : t(
                '需要先连接 ROS Bridge 才能检查关节反馈。',
                'Connect to ROS Bridge before checking joint feedback.',
              );
      });
      if (connected) {
        setState(
          () =>
              _operation = t('正在检测 HAL 关节反馈…', 'Checking HAL joint feedback…'),
        );
        final live = await widget.waitForHal();
        if (!mounted) return;
        setState(() {
          _halLive = live;
          if (live) _restartRequired = false;
          _halDetail = live
              ? t('已收到有效 HAL 关节数据。', 'Valid HAL joint data received.')
              : t(
                  '5 秒内未收到有效 HAL 数据；这也可能由 ROS 域、DDS 或小脑板连接问题引起。',
                  'No valid HAL data received within 5 seconds. ROS domain, DDS or small-board connectivity may also be responsible.',
                );
        });
        if (live) {
          await _approve();
          if (mounted) await _finish();
        }
      } else if (!kIsWeb) {
        _ssh ??= await widget.sshStore.load();
        if (!mounted) return;
        if (_ssh?.isValid == true) {
          final config = _ssh!;
          final inspection = await widget.service.inspectBridge(
            host: widget.host,
            config: config,
            verifyHost: (fingerprint) =>
                _verify(widget.host, config, fingerprint),
          );
          if (!mounted) return;
          setState(() {
            _bridgeInstalled = inspection.installed;
            _bridgeDetail =
                '${inspection.installed == true
                    ? t('已安装，但当前不可连接。', 'Installed, but currently unreachable.')
                    : inspection.installed == false
                    ? t('未安装 ROS Bridge。', 'ROS Bridge is not installed.')
                    : t('未能确定安装状态。', 'Installation status could not be determined.')}\n${inspection.detail}\nSSH: ${config.username}@${widget.host}:${config.port}';
          });
        } else {
          setState(
            () => _bridgeDetail +=
                '\n${t('请配置 SSH 后检测安装状态。', 'Configure SSH to inspect installation status.')}',
          );
        }
      }
    } catch (error) {
      if (mounted)
        setState(
          () => _bridgeDetail += '\n${t('检测未完成', 'Check incomplete')}: $error',
        );
    } finally {
      if (mounted)
        setState(() {
          _working = false;
          _operation = '';
        });
    }
  }

  Future<void> _finish() async {
    if (!mounted || _finished) return;
    setState(() {
      _finished = true;
      _working = false;
    });
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _approve() async {
    try {
      await widget.onApproved?.call(_halSkipped);
    } catch (_) {
      if (mounted)
        setState(
          () => _approvalNotice = t(
            '检查结果未能保存，下次连接会重新检测。',
            'Checks could not be saved; they will run again next time.',
          ),
        );
    }
  }

  Future<void> _skipHal() async {
    if (_working || !_connected) return;
    setState(() {
      _halSkipped = true;
      _working = true;
      _operation = t('正在保存检查结果…', 'Saving connection checks…');
    });
    try {
      await _approve();
      if (mounted) await _finish();
    } finally {
      if (mounted)
        setState(() {
          _working = false;
          _operation = '';
        });
    }
  }

  Future<void> _install() async {
    if (_working || _ssh == null) return;
    setState(() {
      _working = true;
      _operation = t(
        '正在安装或修复 ROS Bridge…',
        'Installing or repairing ROS Bridge…',
      );
    });
    try {
      await widget.installBridge(_ssh!);
    } finally {
      if (mounted)
        setState(() {
          _working = false;
          _operation = '';
        });
    }
    if (mounted) await _check();
  }

  Future<void> _configureHal() async {
    if (_working || _finished) return;
    setState(() {
      _working = true;
      _operation = t('正在检查配置…', 'Inspecting configuration…');
    });
    try {
      final result = await Navigator.of(context).push<HalApplyResult>(
        MaterialPageRoute(
          settings: const RouteSettings(name: '/hal-configuration'),
          builder: (_) => HalConfigurationPage(
            host: widget.host,
            service: widget.service,
            sshStore: widget.sshStore,
            configureSsh: widget.configureSsh,
            verifyHost: widget.verifyHost,
            onChanged: widget.onApprovalReset,
          ),
        ),
      );
      if (!mounted || result == null || !result.changed) return;
      setState(() {
        _restartRequired = true;
        _halSkipped = false;
        _halDetail =
            '${t('已修改文件', 'Changed files')}:\n${result.files.map((file) => file.path).join('\n')}';
      });
    } catch (error) {
      if (mounted) setState(() => _halDetail = '$error');
    } finally {
      if (mounted)
        setState(() {
          _working = false;
          _operation = '';
        });
    }
  }

  Future<void> _showDetails(
    String title,
    String detail, {
    bool bridge = false,
  }) => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(child: SelectableText(detail)),
      ),
      actions: [
        if (bridge && !kIsWeb)
          TextButton(
            key: const ValueKey('preflight-ssh-settings'),
            onPressed: () {
              Navigator.pop(dialogContext);
              unawaited(_check(editSsh: true));
            },
            child: Text(t('SSH 配置', 'SSH settings')),
          ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(t('关闭', 'Close')),
        ),
      ],
    ),
  );

  Future<void> _enableBridge() async {
    if (kIsWeb) {
      await _showDetails(
        'ROS Bridge',
        t(
          '请使用手机或桌面 App 进行 SSH 安装。',
          'Use the mobile or desktop app for SSH installation.',
        ),
      );
    } else if (_bridgeInstalled != null && _ssh != null) {
      await _install();
    } else {
      await _check(editSsh: true);
    }
  }

  Widget _checkRow({
    required String title,
    required String status,
    required bool good,
    required String detail,
    required String id,
    VoidCallback? enable,
    VoidCallback? skip,
  }) => Card(
    margin: const EdgeInsets.symmetric(vertical: 4),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Icon(
            good ? Icons.check_circle_outline : Icons.info_outline,
            size: 22,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          Text(status, key: ValueKey('preflight-$id-status')),
          if (!good && !_working) ...[
            IconButton(
              key: ValueKey('preflight-$id-details'),
              tooltip: t('查看检测结果', 'View check details'),
              icon: const Icon(Icons.info_outline, size: 18),
              onPressed: () =>
                  _showDetails(title, detail, bridge: id == 'bridge'),
            ),
            if (skip != null)
              TextButton(
                key: const ValueKey('preflight-skip-hal'),
                onPressed: skip,
                child: Text(t('跳过', 'Skip')),
              ),
            if (enable != null)
              FilledButton(
                key: ValueKey('preflight-enable-$id'),
                onPressed: enable,
                child: Text(t('开启', 'Enable')),
              ),
          ],
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => TickerMode(
    enabled: ModalRoute.isCurrentOf(context) ?? true,
    child: PopScope(
      canPop: !_working || _finished,
      child: Scaffold(
        key: const ValueKey('robot-preflight-page'),
        appBar: AppBar(
          title: Text(t('连接检测', 'Connection checks')),
          actions: [
            IconButton(
              key: const ValueKey('preflight-recheck'),
              tooltip: t('重新检测', 'Check again'),
              onPressed: _working || _finished ? null : _check,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('${widget.host}:${widget.port}'),
                    const SizedBox(height: 12),
                    if (_working) ...[
                      const LinearProgressIndicator(),
                      const SizedBox(height: 8),
                      Text(_operation),
                      const SizedBox(height: 12),
                    ],
                    _checkRow(
                      title: 'ROS Bridge',
                      id: 'bridge',
                      good: _connected,
                      status: _connected
                          ? t('正常', 'Normal')
                          : _working
                          ? t('检测中', 'Checking')
                          : _bridgeInstalled == false
                          ? t('未安装', 'Not installed')
                          : t('未就绪', 'Not ready'),
                      detail: _bridgeDetail,
                      enable: _enableBridge,
                    ),
                    _checkRow(
                      title: t('HAL 关节反馈', 'HAL joint feedback'),
                      id: 'hal',
                      good: _halLive || _halSkipped,
                      status: _halSkipped
                          ? t('已跳过', 'Skipped')
                          : _halLive
                          ? t('正常', 'Normal')
                          : _working
                          ? t('检测中', 'Checking')
                          : !_connected
                          ? t('待检测', 'Pending')
                          : _restartRequired
                          ? t('待重启', 'Restart required')
                          : t('未开启', 'Not enabled'),
                      detail: _halDetail,
                      enable: !_connected
                          ? null
                          : kIsWeb
                          ? () => _showDetails(
                              'HAL',
                              t(
                                '请使用手机或桌面 App 进行 SSH 配置。',
                                'Use the mobile or desktop app for SSH configuration.',
                              ),
                            )
                          : _configureHal,
                      skip: _connected && !_halLive && !_halSkipped
                          ? _skipHal
                          : null,
                    ),
                    if (_restartRequired)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          t(
                            '已配置，请重启机器人后重新检测。',
                            'Configured. Restart the robot, then check again.',
                          ),
                          key: const ValueKey('preflight-restart-required'),
                        ),
                      ),
                    if (_approvalNotice.isNotEmpty) Text(_approvalNotice),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
