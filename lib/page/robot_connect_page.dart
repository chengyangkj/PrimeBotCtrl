import 'package:flutter/foundation.dart';
import 'ssh_settings_dialog.dart';
import 'robot_scene_loading.dart';
import 'robot_preflight_page.dart';
import 'hal_configuration_page.dart';
import 'package:ros_flutter_gui_app/service/ssh_private_key.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:ros_flutter_gui_app/provider/ros_channel.dart';
import 'package:ros_flutter_gui_app/global/setting.dart';
import 'package:ros_flutter_gui_app/service/ssh_config.dart';
import 'package:ros_flutter_gui_app/service/rosbridge_installer.dart';
import 'package:ros_flutter_gui_app/service/robot_preflight_service.dart';
import 'package:ros_flutter_gui_app/l10n/app_localizations.dart';

class RobotConnectionPage extends StatefulWidget {
  const RobotConnectionPage({
    super.key,
    this.sshStore,
    this.installer,
    this.privateKeyPicker,
    this.preflightService,
  });

  final RobotSshConfigStore? sshStore;
  final RosbridgeInstaller? installer;
  final Future<SshPrivateKeyFile?> Function()? privateKeyPicker;
  final RobotPreflightService? preflightService;

  @override
  State<RobotConnectionPage> createState() => _RobotConnectionPageState();
}

class _RobotConnectionPageState extends State<RobotConnectionPage> {
  final _ipController = TextEditingController();
  final _portController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  final _portFieldKey = GlobalKey<FormFieldState<String>>();
  bool _showPortSettings = false;
  final _log = ValueNotifier<String>('');
  final _logScroll = ScrollController();
  final _installationState = ValueNotifier<({bool running, String message})>((
    running: false,
    message: '',
  ));
  late final RobotSshConfigStore _sshStore;
  late final RosbridgeInstaller _installer;
  late final RobotPreflightService _preflightService;
  late final Future<bool> _initialization;
  bool _isConnecting = false;
  bool _isInstalling = false;
  bool _isConfiguring = false;
  bool get _busy => _isConnecting || _isInstalling || _isConfiguring;
  AppLocalizations get _strings => AppLocalizations.of(context)!;

  @override
  void initState() {
    super.initState();
    _sshStore = widget.sshStore ?? const RobotSshConfigStore();
    _installer = widget.installer ?? RosbridgeInstaller();
    _preflightService = widget.preflightService ?? RobotPreflightService();
    _initialization = _initialize();
  }

  Future<bool> _initialize() async {
    final success = await initGlobalSetting();
    if (mounted) {
      _ipController.text = globalSetting.robotIp;
      final port = int.tryParse(globalSetting.robotPort);
      _portController.text =
          port != null && port >= 1 && port <= 65535 ? '$port' : '9090';
    }
    return success;
  }

  @override
  void dispose() {
    _installer.dispose();
    _preflightService.dispose();
    _ipController.dispose();
    _portController.dispose();
    _log.dispose();
    _installationState.dispose();
    _logScroll.dispose();
    super.dispose();
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  String? _validatePort(String? value) {
    final port = int.tryParse(value ?? '');
    return port == null || port < 1 || port > 65535
        ? _strings.invalid_port
        : null;
  }

  String? _validateHost(String? value) {
    final host = value?.trim() ?? '';
    // Uri builds IPv6 addresses correctly and prevents paths/schemes being
    // accidentally treated as robot addresses.
    if (host.isEmpty ||
        host.contains(RegExp(r'[\s/@?#]')) ||
        host.contains('://')) {
      return _strings.invalid_host;
    }
    return null;
  }

  void _togglePortSettings() {
    if (_showPortSettings && _portFieldKey.currentState?.validate() == false) {
      return;
    }
    setState(() => _showPortSettings = !_showPortSettings);
  }

  void _selectConnection(Uri endpoint) {
    if (_busy) return;
    _ipController.text = endpoint.host;
    _portController.text = '${endpoint.port}';
  }

  @override
  Widget build(BuildContext context) {
    final strings = _strings;
    final theme = Theme.of(context);
    return Scaffold(
      body: FutureBuilder<bool>(
        future: _initialization,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const RobotSceneLoading(label: '正在准备连接…');
          }
          if (snapshot.hasError) {
            return Center(child: Text('${snapshot.error}'));
          }
          final history = globalSetting.robotConnectionHistory;
          return SafeArea(
            child: Stack(
              children: [
                LayoutBuilder(
                  builder:
                      (context, constraints) => SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 64, 24, 32),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: (constraints.maxHeight - 96).clamp(
                              0,
                              double.infinity,
                            ),
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 380),
                              child: Form(
                                key: _formKey,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Center(
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(14),
                                        child: Image.asset(
                                          'assets/branding/primebotctrl-icon.png',
                                          width: 64,
                                          height: 64,
                                          excludeFromSemantics: true,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    Text(
                                      'PrimeBotCtrl',
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.headlineSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                    const SizedBox(height: 32),
                                    TextFormField(
                                      key: const ValueKey('ros-ip'),
                                      controller: _ipController,
                                      enabled: !_busy,
                                      validator: _validateHost,
                                      autocorrect: false,
                                      enableSuggestions: false,
                                      textInputAction: TextInputAction.go,
                                      onFieldSubmitted: (_) {
                                        if (!_busy) _handleConnect();
                                      },
                                      decoration: InputDecoration(
                                        labelText: strings.ip_address,
                                        hintText: '192.168.1.100',
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        suffixIcon: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (history.isNotEmpty)
                                              PopupMenuButton<Uri>(
                                                key: const ValueKey(
                                                  'connection-history',
                                                ),
                                                tooltip: strings
                                                    .robot_connection_history,
                                                icon: const Icon(
                                                  Icons.arrow_drop_down,
                                                ),
                                                enabled: !_busy,
                                                onSelected: _selectConnection,
                                                itemBuilder: (context) => [
                                                  for (final endpoint in history)
                                                    PopupMenuItem(
                                                      value: endpoint,
                                                      child: Text(
                                                        endpoint.authority,
                                                        overflow:
                                                            TextOverflow.ellipsis,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            IconButton(
                                              key: const ValueKey('port-settings'),
                                              tooltip: strings.port_settings,
                                              onPressed: _busy
                                                  ? null
                                                  : _togglePortSettings,
                                              icon: Icon(
                                                _showPortSettings
                                                    ? Icons.expand_less
                                                    : Icons.tune,
                                                size: 20,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    if (_showPortSettings) ...[
                                      const SizedBox(height: 12),
                                      TextFormField(
                                        key: _portFieldKey,
                                        controller: _portController,
                                        enabled: !_busy,
                                        validator: _validatePort,
                                        keyboardType: TextInputType.number,
                                        inputFormatters: [
                                          FilteringTextInputFormatter
                                              .digitsOnly,
                                        ],
                                        decoration: InputDecoration(
                                          labelText: strings.port,
                                          hintText: '9090',
                                          border: OutlineInputBorder(
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 20),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: FilledButton(
                                            onPressed: _busy
                                                ? null
                                                : _handleConnect,
                                            style: FilledButton.styleFrom(
                                              minimumSize: const Size.fromHeight(
                                                50,
                                              ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius: BorderRadius.circular(
                                                  12,
                                                ),
                                              ),
                                            ),
                                            child: Text(
                                              _isInstalling
                                                  ? strings.installing
                                                  : _isConnecting
                                                  ? strings.connecting
                                                  : strings.connect_robot,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        IconButton.filledTonal(
                                          key: const ValueKey(
                                            'connection-manual-check',
                                          ),
                                          tooltip:
                                              Localizations.localeOf(context)
                                                      .languageCode ==
                                                  'zh'
                                              ? '手动检测'
                                              : 'Run connection checks',
                                          onPressed: _busy
                                              ? null
                                              : () => _handleConnect(
                                                  forceCheck: true,
                                                ),
                                          style: IconButton.styleFrom(
                                            minimumSize: const Size(50, 50),
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(
                                                12,
                                              ),
                                            ),
                                          ),
                                          icon: const Icon(
                                            Icons.fact_check_outlined,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (!kIsWeb) IconButton(
                      key: const ValueKey('hal-configuration-manager'),
                      tooltip: Localizations.localeOf(context).languageCode == 'zh' ? 'HAL 配置与回滚' : 'HAL configuration and rollback',
                      onPressed: _busy ? null : _openHalConfiguration,
                      icon: const Icon(Icons.settings_backup_restore, size: 22),
                    ),
                  IconButton(
                    tooltip: strings.setting,
                    onPressed: _busy ? null : _openSettings,
                    icon: const Icon(Icons.settings_outlined, size: 22),
                  ),
                  ]),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openSettings() async {
    if (_validateHost(_ipController.text) == null) {
      globalSetting.setRobotIp(_ipController.text.trim());
    }
    if (_validatePort(_portController.text) == null) {
      globalSetting.setRobotPort(_portController.text);
    }
    await Navigator.pushNamed(context, '/setting');
    if (!mounted) return;
    setState(() {
      _ipController.text = globalSetting.robotIp;
      _portController.text = globalSetting.robotPort;
    });
  }

  Future<void> _openHalConfiguration() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    setState(() => _isConnecting = true);
    try {
      final result = await Navigator.of(context).push<HalApplyResult>(MaterialPageRoute(
        settings: const RouteSettings(name: '/hal-configuration'),
        builder: (_) => HalConfigurationPage(
          host: _ipController.text.trim(), service: _preflightService, sshStore: _sshStore,
          configureSsh: _configureSsh, verifyHost: _verifyHost,
          onChanged: () async { await globalSetting.clearRobotPreflight(); },
        ),
      ));
      if (mounted && result?.changed == true) _message('配置已更新，请手动重启机器人。');
    } finally {
      if (mounted) setState(() => _isConnecting = false);
    }
  }

  Future<void> _handleConnect({bool forceCheck = false}) async {
    if (_busy || !_formKey.currentState!.validate()) return;
    setState(() => _isConnecting = true);
    bool ready = false;
    try {
      final host = _ipController.text.trim();
      final port = int.parse(_portController.text);
      final channel = context.read<RosChannel>();
      final endpoint = Uri(scheme: 'ws', host: host, port: port);
      if (!forceCheck && globalSetting.hasPassedRobotPreflight(endpoint)) {
        ready = await _connectToRobot(host, port);
      }
      if (!ready) {
        ready =
            await Navigator.of(context).push<bool>(
              MaterialPageRoute(
                settings: const RouteSettings(name: '/connection-checks'),
                builder: (_) => RobotPreflightPage(
                  host: host,
                  port: port,
                  service: _preflightService,
                  sshStore: _sshStore,
                  connect: () => _connectToRobot(host, port),
                  waitForHal: channel.waitForHalJointState,
                  configureSsh: _configureSsh,
                  installBridge: _installBridge,
                  verifyHost: _verifyHost,
                  onApprovalReset: () async {
                    await globalSetting.clearRobotPreflight();
                  },
                  onApproved: (halSkipped) async {
                    if (!channel.isConnected)
                      throw StateError(_strings.connect_error);
                    if (!await globalSetting.rememberRobotPreflight(
                      endpoint,
                      halSkipped: halSkipped,
                    )) {
                      throw StateError('Could not save connection checks');
                    }
                  },
                ),
              ),
            ) ??
            false;
      }
      if (ready && !channel.isConnected) {
        ready = false;
        _message(_strings.connect_error);
      }
      if (!ready) await channel.destroyConnection();
    } catch (error) {
      debugPrint('ROS connection failed: $error');
    } finally {
      if (mounted) setState(() => _isConnecting = false);
    }
    if (!mounted) return;
    if (ready) {
      Navigator.pushNamed(context, '/robot');
    }
  }

  Future<bool> _connectToRobot(String host, int port) async {
    globalSetting.setRobotIp(host);
    globalSetting.setRobotPort('$port');
    final endpoint = Uri(scheme: 'ws', host: host, port: port);
    final connected = await context.read<RosChannel>().connect(
      endpoint.toString(),
    );
    if (connected) {
      try {
        if (!await globalSetting.rememberRobotConnection(endpoint)) {
          debugPrint('Could not save robot connection history.');
        }
      } catch (error) {
        debugPrint('Could not save robot connection history: $error');
      }
    }
    return connected;
  }

  Future<RobotSshConfig?> _configureSsh(String host) async {
    setState(() => _isConfiguring = true);
    try {
      final existing = await _sshStore.load();
      if (!mounted) return null;
      final result = await showSshSettingsDialog(
        context: context,
        host: host,
        existing: existing,
        store: _sshStore,
        allowInstall: false,
        privateKeyPicker: widget.privateKeyPicker,
      );
      return result?.config;
    } catch (error) {
      _message('${_strings.ssh_config_error}: $error');
      return null;
    } finally {
      if (mounted) setState(() => _isConfiguring = false);
    }
  }

  void _appendLog(String text) {
    if (!mounted) return;
    final shouldFollow =
        !_logScroll.hasClients || _logScroll.position.extentAfter < 40;
    final value = _log.value + text;
    _log.value = value;
    if (shouldFollow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _logScroll.hasClients) {
          _logScroll.jumpTo(_logScroll.position.maxScrollExtent);
        }
      });
    }
  }

  Future<bool> _verifyHost(String host, int port, String fingerprint) async {
    final trusted = await _sshStore.fingerprint(host, port);
    if (trusted == fingerprint) return true;
    if (trusted != null) {
      _appendLog('${_strings.ssh_host_changed}\n');
      return false;
    }
    if (!mounted) return false;
    final accepted = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: Text(_strings.ssh_trust_host),
            content: SelectableText('$host:$port\n$fingerprint'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(_strings.ssh_cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(_strings.ssh_trust),
              ),
            ],
          ),
    );
    if (accepted == true) await _sshStore.trust(host, port, fingerprint);
    return accepted == true;
  }

  Future<void> _showInstallationDialog() {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final strings = AppLocalizations.of(dialogContext)!;
        final colors = Theme.of(dialogContext).colorScheme;
        return ValueListenableBuilder<({bool running, String message})>(
          valueListenable: _installationState,
          builder:
              (context, state, _) => PopScope(
                canPop: !state.running,
                child: Dialog(
                  key: const ValueKey('installation-progress-dialog'),
                  insetPadding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 560,
                      maxHeight: MediaQuery.sizeOf(context).height - 48,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.bridge_install_title,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              if (state.running) ...[
                                const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                                const SizedBox(width: 12),
                              ],
                              Expanded(child: Text(state.message)),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(child: Text(strings.install_log)),
                              IconButton(
                                tooltip: strings.copy_log,
                                icon: const Icon(Icons.copy, size: 18),
                                onPressed: () async {
                                  await Clipboard.setData(
                                    ClipboardData(text: _log.value),
                                  );
                                  if (dialogContext.mounted) {
                                    ScaffoldMessenger.of(
                                      dialogContext,
                                    ).showSnackBar(
                                      SnackBar(
                                        content: Text(strings.log_copied),
                                      ),
                                    );
                                  }
                                },
                              ),
                            ],
                          ),
                          Flexible(
                            child: Container(
                              height: 400,
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: colors.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: ValueListenableBuilder<String>(
                                valueListenable: _log,
                                builder:
                                    (context, log, _) => SingleChildScrollView(
                                      controller: _logScroll,
                                      child: SelectableText(
                                        log,
                                        style: const TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              key: const ValueKey('close-installation-dialog'),
                              onPressed:
                                  state.running
                                      ? null
                                      : () => Navigator.pop(dialogContext),
                              child: Text(
                                MaterialLocalizations.of(
                                  context,
                                ).closeButtonLabel,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
        );
      },
    );
  }

  Future<void> _installBridge(RobotSshConfig config) async {
    if (!_formKey.currentState!.validate()) return;
    final host = _ipController.text.trim();
    final port = int.parse(_portController.text);
    setState(() {
      _isConfiguring = false;
      _isInstalling = true;
    });
    _log.value = '';
    _installationState.value = (running: true, message: _strings.installing);
    final dialog = _showInstallationDialog();
    var resultMessage = _strings.install_failed;
    try {
      // Let the foreground dialog paint before installation starts emitting logs.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await _installer.install(
        host: host,
        bridgePort: port,
        config: config,
        onLog: _appendLog,
        verifyHost:
            (fingerprint) => _verifyHost(host, config.port, fingerprint),
      );
      if (!mounted) return;
      _appendLog('${_strings.install_success}\n');
      final connected = await _connectToRobot(host, port);
      if (!mounted) return;
      resultMessage =
          connected ? _strings.bridge_connected : _strings.bridge_unreachable;
      _appendLog('$resultMessage\n');
    } catch (error) {
      if (!mounted) return;
      _appendLog('${_strings.install_failed}: $error\n');
    } finally {
      if (mounted) {
        setState(() {
          _isInstalling = false;
          _isConfiguring = false;
        });
        _installationState.value = (running: false, message: resultMessage);
      }
    }
    // Retain the result and logs until the user closes the dialog.
    await dialog;
  }
}
