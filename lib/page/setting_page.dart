import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ros_flutter_gui_app/global/setting.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'ssh_settings_dialog.dart';
import 'image_topic_dialog.dart';
import 'package:provider/provider.dart';
import 'package:ros_flutter_gui_app/provider/ros_channel.dart';
import 'package:ros_flutter_gui_app/service/ssh_config.dart';
import 'package:ros_flutter_gui_app/service/ssh_private_key.dart';
import 'package:flutter/services.dart';
import 'package:ros_flutter_gui_app/l10n/app_localizations.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.sshStore, this.privateKeyPicker});

  final RobotSshConfigStore? sshStore;
  final Future<SshPrivateKeyFile?> Function()? privateKeyPicker;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final Map<String, String> _settings = {};
  RobotSshConfig? _sshConfig;
  bool _sshLoading = true;
  String? _sshError;
  late final RobotSshConfigStore _sshStore;
  String _version = '';
  Orientation _selectedOrientation = Orientation.landscape;

  @override
  void initState() {
    super.initState();
    _loadSettings();
    _loadVersion();
    _loadOrientation();
    _sshStore = widget.sshStore ?? const RobotSshConfigStore();
    _loadSshConfig();
  }

  Future<void> _loadVersion() async {
    final packageInfo = await PackageInfo.fromPlatform();
    if (!mounted) return;
    setState(() {
      _version = packageInfo.version;
    });
  }

  void _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys();
    final Map<String, String> newSettings = {};

    for (String key in keys) {
      final value = prefs.get(key);
      newSettings[key] = value?.toString() ?? '';
    }

    if (!mounted) return;
    setState(() {
      _settings.clear();
      _settings.addAll(newSettings);
    });
  }

  Future<void> _showEditDialog(String key, String currentValue) async {
    final controller = TextEditingController(text: currentValue);
    return showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder:
          (context) => Theme(
            data: Theme.of(context).copyWith(
              dialogBackgroundColor: Theme.of(
                context,
              ).dialogBackgroundColor.withOpacity(1.0),
            ),
            child: AlertDialog(
              title: Text('Edit ${_getDisplayName(key)}'),
              content: TextField(
                controller: controller,
                decoration: InputDecoration(
                  hintText: 'Please input ${_getDisplayName(key)}',
                  border: const OutlineInputBorder(),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(AppLocalizations.of(context)!.cancel),
                ),
                TextButton(
                  onPressed: () async {
                    await _saveSettings(key, controller.text);
                    Navigator.pop(context);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            AppLocalizations.of(context)!.config_saved,
                          ),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                  child: Text(AppLocalizations.of(context)!.ok),
                ),
              ],
            ),
          ),
    );
  }

  String _getDisplayName(String key) {
    final Map<String, String> displayNames = {
      'robotIp': AppLocalizations.of(context)!.ip_address,
      'robotPort': AppLocalizations.of(context)!.port,
      'OdometryTopic': AppLocalizations.of(context)!.odometry_topic,
      'BatteryTopic': AppLocalizations.of(context)!.battery_topic,
      'BmsTopic': AppLocalizations.of(context)!.bms_topic,
      'obstacleTopic': '障碍物点云话题',
      'imageWidth': AppLocalizations.of(context)!.image_width,
      'imageHeight': AppLocalizations.of(context)!.image_height,
    };
    return displayNames[key] ?? key;
  }

  Future<void> _saveSettings(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();

    await prefs.setString(key, value);
    switch (key) {
      case 'robotIp':
        globalSetting.setRobotIp(value);
        break;
      case 'robotPort':
        globalSetting.setRobotPort(value);
        break;
      case 'OdometryTopic':
        globalSetting.setOdomTopic(value);
        break;
      case 'obstacleTopic':
        if (!mounted) return;
        await context.read<RosChannel>().setPointCloudTopic(value);
        break;
      case 'BmsTopic':
        globalSetting.setBmsTopic(value);
        break;
      case 'BatteryTopic':
        globalSetting.setBatteryTopic(value);
        break;
      case 'imageWidth':
        globalSetting.setImageWidth(double.parse(value));
        break;
      case 'imageHeight':
        globalSetting.setImageHeight(double.parse(value));
        break;
    }

    _loadSettings();
  }

  List<Widget> _buildSettingGroups() {
    return [
      _buildLanguageSection(),
      _buildSshSection(),
      _buildBasicSection(),
      _buildTopicSection(),
      _buildOrientationSection(),
      // ... 其他设置组
    ];
  }

  Widget _buildLanguageSection() {
    return _buildSection(AppLocalizations.of(context)!.language, [
      ListTile(
        title: Text(AppLocalizations.of(context)!.language),
        trailing: DropdownButton<String>(
          value:
              (_settings['language'] ?? 'zh') == 'zh'
                  ? AppLocalizations.of(context)!.zh
                  : AppLocalizations.of(context)!.en,
          dropdownColor:
              Theme.of(context).brightness == Brightness.dark
                  ? Colors.grey[800]
                  : Colors.white,
          onChanged: (String? newValue) {
            if (newValue != null) {
              setState(() {
                if (newValue == AppLocalizations.of(context)!.en) {
                  _settings['language'] = 'en';
                  _saveLanguage('en');
                  globalSetting.setLanguage(Locale('en'));
                } else if (newValue == AppLocalizations.of(context)!.zh) {
                  _settings['language'] = 'zh';
                  _saveLanguage('zh');
                  globalSetting.setLanguage(Locale('zh'));
                }
              });
            }
          },
          items:
              [
                AppLocalizations.of(context)!.en,
                AppLocalizations.of(context)!.zh,
              ].map<DropdownMenuItem<String>>((String language) {
                return DropdownMenuItem<String>(
                  value: language,
                  child: Text(language),
                );
              }).toList(),
        ),
      ),
    ]);
  }

  Future<void> _saveLanguage(String language) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('language', language);
  }

  Future<void> _loadSshConfig() async {
    try {
      final config = await _sshStore.load();
      if (mounted) {
        setState(() {
          _sshConfig = config;
          _sshLoading = false;
          _sshError = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _sshLoading = false;
          _sshError = AppLocalizations.of(context)!.ssh_config_error;
        });
      }
    }
  }

  Future<void> _editSshConfig() async {
    await showSshSettingsDialog(
      context: context,
      store: _sshStore,
      existing: _sshConfig,
      privateKeyPicker: widget.privateKeyPicker,
    );
    await _loadSshConfig();
  }

  Widget _buildSshSection() {
    final strings = AppLocalizations.of(context)!;
    final config = _sshConfig;
    return _buildSection(strings.ssh_settings, [
      ListTile(
        key: const ValueKey('settings-ssh'),
        leading: const Icon(Icons.key_outlined),
        title: Text(strings.ssh_settings),
        subtitle: Text(
          _sshError ??
              (config == null
                  ? strings.ssh_not_configured
                  : '${config.username} · ${config.authMethod == SshAuthMethod.privateKey ? strings.ssh_auth_private_key : strings.ssh_auth_password} · ${config.port}'),
        ),
        trailing:
            _sshLoading
                ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
                : const Icon(Icons.chevron_right),
        onTap: _sshLoading ? null : _editSshConfig,
      ),
    ]);
  }

  Widget _buildSection(String title, List<Widget> children) {
    final theme = Theme.of(context);
    final isDarkMode = theme.brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            title,
            style: TextStyle(
              color: isDarkMode ? Colors.grey[300] : Colors.grey,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Material(
            color: isDarkMode ? Colors.grey[800] : Colors.white,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: Colors.grey.withValues(alpha: 0.2)),
            ),
            child: Column(children: children),
          ),
        ),
      ],
    );
  }

  Widget _buildSettingItem(String key, String value) {
    final theme = Theme.of(context);
    final isDarkMode = theme.brightness == Brightness.dark;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _showEditDialog(key, value),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: Colors.grey.withOpacity(0.2),
                width: 0.5,
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  _getDisplayName(key),
                  style: TextStyle(
                    fontSize: 16,
                    color: isDarkMode ? Colors.white : Colors.black,
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  value,
                  style: TextStyle(
                    color: isDarkMode ? Colors.grey[400] : Colors.grey,
                    fontSize: 16,
                  ),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                  textAlign: TextAlign.right,
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right,
                color: isDarkMode ? Colors.grey[400] : Colors.grey,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBasicSection() =>
      _buildSection(AppLocalizations.of(context)!.basic_setting, [
        _buildSettingItem('robotIp', _settings['robotIp'] ?? '127.0.0.1'),
        _buildSettingItem('robotPort', _settings['robotPort'] ?? '9090'),
      ]);
  Widget _buildTopicSection() =>
      _buildSection(AppLocalizations.of(context)!.topic_setting, [
        _buildSettingItem('obstacleTopic', globalSetting.obstacleTopic),
        _buildSettingItem('OdometryTopic', globalSetting.odomTopic),
        _buildSettingItem('BmsTopic', globalSetting.bmsTopic),
        _buildSettingItem('BatteryTopic', globalSetting.batteryTopic),
        ListTile(
          key: const ValueKey('settings-image-topic'),
          title: Text(AppLocalizations.of(context)!.image_topic),
          subtitle: Text(globalSetting.compressedImageTopic),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            await showImageTopicDialog(
              context,
              channel: Provider.of<RosChannel?>(context, listen: false),
            );
            if (mounted) setState(() {});
          },
        ),
      ]);

  Widget _buildOrientationSection() {
    return _buildSection(AppLocalizations.of(context)!.app_setting, [
      ListTile(
        title: Text(AppLocalizations.of(context)!.screen_orientation),
        trailing: DropdownButton<Orientation>(
          value: _selectedOrientation,
          dropdownColor:
              Theme.of(context).brightness == Brightness.dark
                  ? Colors.grey[800]
                  : Colors.white,
          onChanged: (Orientation? newValue) {
            if (newValue != null) {
              setState(() {
                _selectedOrientation = newValue;
                _setOrientation(newValue);
                _saveOrientation(newValue);
              });
            }
          },
          items:
              Orientation.values.map<DropdownMenuItem<Orientation>>((
                Orientation orientation,
              ) {
                return DropdownMenuItem<Orientation>(
                  value: orientation,
                  child: Text(
                    orientation == Orientation.portrait
                        ? AppLocalizations.of(context)!.portrait
                        : AppLocalizations.of(context)!.landscape,
                  ),
                );
              }).toList(),
        ),
      ),
    ]);
  }

  Future<void> _loadOrientation() async {
    final prefs = await SharedPreferences.getInstance();
    final orientationValue =
        prefs.getString('screenOrientation') ?? 'landscape';
    _selectedOrientation =
        orientationValue == 'portrait'
            ? Orientation.portrait
            : Orientation.landscape;
    _setOrientation(_selectedOrientation);
  }

  void _setOrientation(Orientation orientation) {
    if (orientation == Orientation.portrait) {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
    } else {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
  }

  Future<void> _saveOrientation(Orientation orientation) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'screenOrientation',
      orientation == Orientation.portrait ? 'portrait' : 'landscape',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDarkMode = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDarkMode ? Colors.grey[900] : Colors.grey[100],
      appBar: AppBar(
        title: Text(AppLocalizations.of(context)!.setting),
        elevation: 0,
        actions: [
          Center(
            child: Padding(
              padding: const EdgeInsets.only(right: 16.0),
              child: Text('v$_version', style: const TextStyle(fontSize: 14)),
            ),
          ),
        ],
      ),
      body: ListView(children: _buildSettingGroups()),
    );
  }
}
