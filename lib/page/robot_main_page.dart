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
import 'robot_color_editor.dart';
import 'robot_scene_loading.dart';
import 'robot_model_menu.dart';
import 'robot_view_mode_button.dart';
import '../provider/robot_color_provider.dart';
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
  bool _foreground = true, _fixedView = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _updateCloud() => unawaited(
    _channel?.setPointCloudEnabled(
          _foreground && ModalRoute.of(context)?.isCurrent != false,
        ) ??
        Future<void>.value(),
  );

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _updateCloud();
  }

  final _models = <String, Future<UrdfModel>>{};
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  Future<UrdfModel> _loadModel(String kind) =>
      _models.putIfAbsent(kind, () async {
        debugPrint('Robot 3D: loading $kind model');
        final model = await UrdfModel.load(
          kind,
        ).timeout(const Duration(seconds: 30));
        debugPrint('Robot 3D: $kind model loaded');
        return model;
      });
  RobotColorEditorController? _colorSheet;

  void _selectModel(String kind) {
    _colorSheet?.close();
    _channel!.remote.stop();
    globalSetting.setRobotModel(kind);
    setState(() => _selection = kind);
  }

  Future<void> _editColors(String kind) async {
    final previous = _colorSheet;
    previous?.close();
    if (previous != null) await previous.closed;
    if (!mounted) return;
    _selectModel(kind);
    try {
      final model = await _loadModel(kind);
      if (!mounted || _selection != kind) return;
      final sheet = showRobotColorEditor(context, model);
      _colorSheet = sheet;
      sheet?.closed.whenComplete(() {
        if (identical(_colorSheet, sheet)) _colorSheet = null;
      });
    } catch (error, stack) {
      debugPrint('Robot color editor failed: $error\n$stack');
      if (mounted) showControlToast(context, '模型加载失败，请重试');
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _channel = context.read<RosChannel>();
    _selection = globalSetting.robotModel;
    _updateCloud();
  }

  @override
  void dispose() {
    _colorSheet?.close();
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
    final editingColors =
        (context.watch<RobotColorProvider?>()?.editorWidth ?? 0) > 0;
    return Scaffold(
      key: _scaffoldKey,
      body: Stack(
        children: [
          Positioned.fill(
            child: ValueListenableBuilder<RobotIdentity?>(
              valueListenable: channel.robotIdentity,
              builder: (context, identity, _) {
                final kind = _kind(identity);
                if (kind == null)
                  return const ColoredBox(color: Color(0xff19232d));
                final future = _loadModel(kind);
                return FutureBuilder<UrdfModel>(
                  key: ValueKey('loader-$kind'),
                  future: future,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('机器人模型加载失败'),
                            TextButton(
                              onPressed: () =>
                                  setState(() => _models.remove(kind)),
                              child: const Text('重试'),
                            ),
                          ],
                        ),
                      );
                    }
                    if (!snapshot.hasData) {
                      return const RobotSceneLoading(label: '正在加载机器人模型…');
                    }
                    return UrdfViewer(
                      key: ValueKey(kind),
                      model: snapshot.data!,
                      joints: channel.joints,
                      bodyPosture: channel.bodyPosture,
                      motion: channel.surfaceMotion,
                      remote: channel.remote,
                      fixedView: _fixedView,
                      showAppearanceToggle: false,
                      cloud: channel.obstacles,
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
                RobotViewModeButton(
                  fixed: _fixedView,
                  onPressed: () => setState(() => _fixedView = !_fixedView),
                ),
                RobotModelMenu(
                  selection: _selection,
                  onSelected: _selectModel,
                  onEditColors: context.watch<RobotColorProvider?>() == null
                      ? null
                      : (kind) => unawaited(_editColors(kind)),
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
          if (!editingColors) const GamepadWidget(),
          if (!editingColors)
            Positioned(
              right: 12,
              bottom: 12,
              child: McActionMenu(
                remote: channel.remote,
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
