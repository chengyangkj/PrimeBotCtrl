import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ros_flutter_gui_app/basic/urdf_model.dart';
import 'package:ros_flutter_gui_app/basic/robot_identity.dart';
import 'package:ros_flutter_gui_app/global/setting.dart';
import 'package:ros_flutter_gui_app/provider/ros_channel.dart';
import 'damping_button.dart';
import 'control_style.dart';
import 'app_theme_button.dart';
import 'control_toast.dart';
import 'gamepad_widget.dart';
import 'mc_action_menu.dart';
import 'robot_status_bar.dart';
import 'urdf_viewer.dart';

class RobotMainPage extends StatefulWidget {
  const RobotMainPage({super.key, this.robotSurfaceBuilder});
  final UrdfSurfaceBuilder? robotSurfaceBuilder;
  @override
  State<RobotMainPage> createState() => _RobotMainPageState();
}

class _RobotMainPageState extends State<RobotMainPage>
    with WidgetsBindingObserver {
  RosChannel? _channel;
  String _selection = 'auto';
  bool _cloud = true, _foreground = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _updateCloud() => unawaited(
    _channel?.setPointCloudEnabled(
          _cloud && _foreground && ModalRoute.of(context)?.isCurrent != false,
        ) ??
        Future<void>.value(),
  );

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _updateCloud();
  }

  final _models = <String, Future<UrdfModel>>{};
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _channel = context.read<RosChannel>();
    _selection = globalSetting.robotModel;
    _updateCloud();
  }

  @override
  void dispose() {
    unawaited(_channel?.setPointCloudEnabled(false) ?? Future<void>.value());
    WidgetsBinding.instance.removeObserver(this);
    _channel?.remote.stop();
    super.dispose();
  }

  String? _kind(RobotIdentity? identity) {
    if (_selection != 'auto') return _selection;
    if (identity == null) return null;
    final series = identity.series.toUpperCase();
    if (series.startsWith('T1') ||
        series.startsWith('QD1') ||
        identity.family == RobotFamily.quadruped ||
        identity.family == RobotFamily.hybrid)
      return 't1';
    if (series.startsWith('Q1') || identity.family == RobotFamily.qSeries)
      return 'q1';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final channel = _channel!;
    final size = MediaQuery.sizeOf(context);
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: ValueListenableBuilder<RobotIdentity?>(
              valueListenable: channel.robotIdentity,
              builder: (context, identity, _) {
                final kind = _kind(identity);
                if (kind == null)
                  return const ColoredBox(color: Color(0xff19232d));
                final future = _models.putIfAbsent(
                  kind,
                  () => UrdfModel.load(kind),
                );
                return FutureBuilder<UrdfModel>(
                  key: ValueKey('loader-$kind'),
                  future: future,
                  builder: (context, snapshot) {
                    if (snapshot.hasError)
                      return const Center(child: Icon(Icons.error_outline));
                    if (!snapshot.hasData)
                      return const Center(child: CircularProgressIndicator());
                    return UrdfViewer(
                      key: ValueKey(kind),
                      model: snapshot.data!,
                      joints: channel.joints,
                      bodyPosture: channel.bodyPosture,
                      motion: channel.surfaceMotion,
                      showAppearanceToggle: false,
                      cloud: _cloud ? channel.obstacles : null,
                      surfaceBuilder: widget.robotSurfaceBuilder,
                    );
                  },
                );
              },
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: RobotStatusBar(channel: channel),
          ),
          Positioned(
            right: 5,
            top: 30,
            child: Row(
              spacing: 6,
              children: [
                IconButton(
                  key: const ValueKey('obstacle-cloud-toggle'),
                  tooltip: '障碍物点云',
                  style: IconButton.styleFrom(
                    backgroundColor: _cloud
                        ? controlSelectedSurface(context)
                        : controlSurface(context),
                    foregroundColor: controlForeground(context),
                    side: BorderSide(
                      color: controlBorder(context).withValues(alpha: 0.5),
                    ),
                    minimumSize: const Size(36, 36),
                    iconSize: 20,
                  ),
                  onPressed: () {
                    setState(() => _cloud = !_cloud);
                    _updateCloud();
                    showControlToast(
                      context,
                      _cloud ? '已开启障碍物点云，等待机器人数据' : '已隐藏障碍物点云',
                    );
                  },
                  icon: const Icon(Icons.scatter_plot_outlined),
                ),
                PopupMenuButton<String>(
                  tooltip: '机器人模型',
                  initialValue: _selection,
                  onSelected: (value) {
                    channel.remote.stop();
                    globalSetting.setRobotModel(value);
                    setState(() => _selection = value);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'auto', child: Text('自动识别')),
                    PopupMenuItem(value: 'q1', child: Text('Q1')),
                    PopupMenuItem(value: 't1', child: Text('T1')),
                  ],
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: controlSurface(context),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: controlBorder(context).withValues(alpha: 0.5),
                      ),
                    ),
                    child: Icon(
                      Icons.view_in_ar,
                      size: 20,
                      color: controlForeground(context),
                    ),
                  ),
                ),
                const AppThemeButton(),
              ],
            ),
          ),
          Positioned(
            left: size.width < 540 ? 10 : 174,
            bottom: size.width < 540 ? 295 : 18,
            child: DampingButton(
              sendDamping: channel.setDampingMode,
              onHoldStarted: channel.remote.stop,
            ),
          ),
          const GamepadWidget(),
          Positioned(
            right: 12,
            bottom: 12,
            child: McActionMenu(
              liveState: channel.mcState,
              onOpenChanged: (open) {
                if (open) channel.remote.stop();
              },
              readIdentity: channel.getRobotIdentity,
              loadActions: channel.listMcActions,
              readCurrent: channel.getMcAction,
              sendAction: channel.setMcAction,
            ),
          ),
        ],
      ),
    );
  }
}
