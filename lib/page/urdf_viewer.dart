import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:three_js/three_js.dart' as three;
import 'package:provider/provider.dart';
import '../basic/robot_colors.dart';
import '../provider/robot_color_provider.dart';
import 'robot_color_editor.dart';
import 'robot_scene_loading.dart';
import 'package:ros_flutter_gui_app/basic/urdf_model.dart';
import 'package:ros_flutter_gui_app/basic/joint_telemetry.dart';
import 'package:ros_flutter_gui_app/basic/body_posture.dart';
import 'package:ros_flutter_gui_app/basic/surface_motion.dart';
import 'package:ros_flutter_gui_app/basic/obstacle_cloud.dart';
import 'package:ros_flutter_gui_app/display/urdf_three_scene.dart';
import 'app_theme_button.dart';
import '../basic/battery_telemetry.dart';

export 'package:ros_flutter_gui_app/display/urdf_three_scene.dart';

typedef UrdfSurfaceBuilder =
    Widget Function(BuildContext context, UrdfThreeScene scene);

class UrdfViewer extends StatefulWidget {
  const UrdfViewer({
    super.key,
    required this.model,
    required this.joints,
    this.cloud,
    this.bodyPosture,
    this.motion,
    this.battery,
    this.showAppearanceToggle = true,
    this.surfaceBuilder,
  });
  final UrdfModel model;
  final JointTelemetry joints;
  final ObstacleCloud? cloud;
  final BodyPostureTelemetry? bodyPosture;
  final SurfaceMotion? motion;
  final ValueListenable<BatteryTelemetry?>? battery;
  final bool showAppearanceToggle;
  // Allows hosts/tests to supply a surface without opening a native GL context.
  final UrdfSurfaceBuilder? surfaceBuilder;
  @override
  State<UrdfViewer> createState() => _UrdfViewerState();
}

class _UrdfViewerState extends State<UrdfViewer> {
  late UrdfThreeScene _scene;
  late Set<String> _jointNames;
  bool _reportedUnmatchedJoints = false;
  final _pointers = <int, Offset>{};
  double _pinchDistance = 0, _pinchZoom = 1, _panZoomStartZoom = 1;

  void _orbit(Offset delta) {
    _scene.yaw -= delta.dx * 0.009;
    _scene.pitch = (_scene.pitch + delta.dy * 0.007).clamp(0.05, 1.25);
  }

  void _anchorPinch() {
    if (_pointers.length == 2) {
      final points = _pointers.values.toList();
      _pinchDistance = (points[0] - points[1]).distance;
      _pinchZoom = _scene.zoom;
    }
  }

  void _pointerDown(PointerDownEvent event) {
    _pointers[event.pointer] = event.localPosition;
    _anchorPinch();
  }

  void _pointerMove(PointerMoveEvent event) {
    final previous = _pointers[event.pointer];
    if (previous == null) return;
    _pointers[event.pointer] = event.localPosition;
    if (_pointers.length == 1) {
      _orbit(event.localPosition - previous);
    } else if (_pointers.length == 2 && _pinchDistance > 0) {
      final points = _pointers.values.toList();
      _scene.zoom =
          (_pinchZoom * (points[0] - points[1]).distance / _pinchDistance)
              .clamp(0.65, 3.0);
    }
    _scene.updateCamera();
  }

  void _pointerEnd(PointerEvent event) {
    _pointers.remove(event.pointer);
    _anchorPinch();
  }

  @override
  void initState() {
    super.initState();
    _createScene();
    _listen();
    _sync();
    _scene.initializeRearView();
  }

  void _createScene() {
    _scene = UrdfThreeScene(widget.model);
    _reportedUnmatchedJoints = false;
    _jointNames = widget.model.movableJoints
        .map((j) => canonicalJointName(j.name))
        .toSet();
  }

  void _listen() {
    widget.joints.addListener(_sync);
    widget.cloud?.addListener(_syncCloud);
    widget.bodyPosture?.addListener(_syncBody);
    widget.motion?.addListener(_syncMotion);
    widget.battery?.addListener(_syncBattery);
  }

  @override
  void didUpdateWidget(covariant UrdfViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previousYaw = _scene.yaw;
    final previousPitch = _scene.pitch;
    final previousZoom = _scene.zoom;
    oldWidget.joints.removeListener(_sync);
    oldWidget.cloud?.removeListener(_syncCloud);
    oldWidget.bodyPosture?.removeListener(_syncBody);
    oldWidget.motion?.removeListener(_syncMotion);
    oldWidget.battery?.removeListener(_syncBattery);
    if (oldWidget.model != widget.model) {
      _pointers.clear();
      _scene.dispose();
      _createScene();
    }
    _listen();
    _sync();
    if (oldWidget.model != widget.model) {
      _scene.yaw = previousYaw;
      _scene.pitch = previousPitch;
      _scene.zoom = previousZoom;
      _scene.updateCamera();
    }
  }

  void _sync() {
    final received = widget.joints.positions;
    final pose = {
      for (final e in received.entries)
        if (_jointNames.contains(e.key)) e.key: e.value,
    };
    _scene.updatePose(pose);
    if (pose.isEmpty && received.isNotEmpty && !_reportedUnmatchedJoints) {
      _reportedUnmatchedJoints = true;
      debugPrint(
        'No received joint names match the loaded URDF (root: ${widget.model.root}). '
        'Received: ${received.keys.join(', ')}',
      );
    }
    _scene.updateBodyPosture(widget.bodyPosture?.value);
    _syncMotion();
    _syncBattery();
    _syncCloud();
  }

  void _syncBody() {
    _scene.updateBodyPosture(widget.bodyPosture?.value);
    _syncCloud();
  }

  void _syncMotion() => _scene.updateVelocity(
    widget.motion?.value ?? const SurfaceVelocity(0, 0),
  );

  void _syncBattery() => _scene.updateBattery(widget.battery?.value);

  void _syncCloud() {
    _scene.updateCloud(
      widget.cloud?.inRobotFrame(widget.model.root, _scene.transforms) ??
          const [],
    );
  }

  @override
  void dispose() {
    widget.joints.removeListener(_sync);
    widget.cloud?.removeListener(_syncCloud);
    widget.bodyPosture?.removeListener(_syncBody);
    widget.motion?.removeListener(_syncMotion);
    widget.battery?.removeListener(_syncBattery);
    _scene.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<RobotColorProvider?>();
    _scene.setColors(colors?.colors ?? _originalColors);
    _scene.setEditorInset(colors?.editorWidth ?? 0);
    _scene.setDark(Theme.of(context).brightness == Brightness.dark);
    return Stack(
      children: [
        Positioned.fill(
          child: Listener(
            key: const ValueKey('robot-3d-gestures'),
            behavior: HitTestBehavior.opaque,
            // Raw pointer events do not compete with three_js's internal scale recognizer.
            onPointerDown: _pointerDown,
            onPointerMove: _pointerMove,
            onPointerUp: _pointerEnd,
            onPointerCancel: _pointerEnd,
            onPointerSignal: (event) {
              if (event is PointerScrollEvent) {
                _scene.zoom =
                    (_scene.zoom * math.exp(-event.scrollDelta.dy * 0.0015))
                        .clamp(0.65, 3.0);
                _scene.updateCamera();
              }
            },
            onPointerPanZoomStart: (_) {
              _panZoomStartZoom = _scene.zoom;
            },
            onPointerPanZoomUpdate: (event) {
              _orbit(event.panDelta);
              _scene.zoom = (_panZoomStartZoom * event.scale).clamp(0.65, 3.0);
              _scene.updateCamera();
            },
            child: RepaintBoundary(
              key: const ValueKey('robot-3d-scene'),
              child:
                  widget.surfaceBuilder?.call(context, _scene) ??
                  _UrdfGpuSurface(key: ObjectKey(_scene), scene: _scene),
            ),
          ),
        ),
        if (widget.showAppearanceToggle)
          Positioned(
            right: 14,
            top: 14,
            child: Row(
              spacing: 6,
              children: [
                RobotColorButton(model: widget.model),
                const AppThemeButton(),
              ],
            ),
          ),
      ],
    );
  }
}

final _originalColors = RobotColors();

class _UrdfGpuSurface extends StatefulWidget {
  const _UrdfGpuSurface({super.key, required this.scene});
  final UrdfThreeScene scene;
  @override
  State<_UrdfGpuSurface> createState() => _UrdfGpuSurfaceState();
}

class _UrdfGpuSurfaceState extends State<_UrdfGpuSurface>
    with WidgetsBindingObserver {
  late final _SafeThreeJS _three;
  bool _foreground = true, _reducedMotion = false;
  Object? _error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _three = _SafeThreeJS(
      loadingWidget: const RobotSceneLoading(label: '正在启动 3D 场景…'),
      onError: (error) {
        if (mounted) setState(() => _error = error);
      },
      settings: three.Settings(
        enableShadowMap: false,
        antialias: true,
        clearColor: 0x07121c,
        stencil: false,
      ),
      setup: () async {
        await widget.scene.loadEnvironment();
        widget.scene.updateCamera(width: _three.width, height: _three.height);
        _three.addAnimationEvent(
          (dt) => widget.scene.animate(dt, reducedMotion: _reducedMotion),
        );
      },
      onSetupComplete: () {
        if (mounted) setState(() {});
      },
      windowResizeUpdate: (size) {
        widget.scene.updateCamera(width: size.width, height: size.height);
      },
    );
    // Assign before async initialization, so an early route exit can dispose safely.
    _three.scene = widget.scene.scene;
    _three.camera = widget.scene.camera;
  }

  void _updateVisibility() {
    final visible = _foreground && TickerMode.of(context);
    if (_three.visible != visible) {
      // three_js also sizes its texture widget from this flag. Rebuild on resume.
      setState(() => _three.visible = visible);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
    final resolution = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.5);
    _three.settings.screenResolution = resolution;
    _three.setResolution(resolution);
    _updateVisibility();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _updateVisibility();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _three.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.view_in_ar_outlined, size: 32),
            const SizedBox(height: 8),
            const Text('3D 渲染暂不可用'),
            TextButton(
              onPressed: () {
                setState(() => _error = null);
                unawaited(_three.initPlatformState());
              },
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    return _three.build();
  }
}

// three_js schedules native initialization asynchronously. Defer its disposal if
// a route exits during initialization, then release the texture once it finishes.
class _SafeThreeJS extends three.ThreeJS {
  _SafeThreeJS({
    required this.onError,
    required super.settings,
    required super.setup,
    required super.onSetupComplete,
    super.loadingWidget,
    super.windowResizeUpdate,
  });
  final void Function(Object) onError;
  bool _closing = false, _initializing = false;
  @override
  Future<void> initPlatformState() async {
    if (_closing || _initializing) return;
    _initializing = true;
    debugPrint('Robot 3D: initializing renderer');
    try {
      await super.initPlatformState();
      debugPrint('Robot 3D: renderer ready');
    } catch (error, stack) {
      debugPrint('Robot 3D initialization failed: $error\n$stack');
      if (!_closing) onError(error);
    } finally {
      _initializing = false;
      if (_closing) super.dispose();
    }
  }

  @override
  void dispose() {
    if (_closing) return;
    _closing = true;
    visible = false;
    if (!_initializing) super.dispose();
  }
}
