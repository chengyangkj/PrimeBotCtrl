import 'package:flutter/material.dart';
import 'dart:async';
import 'package:provider/provider.dart';
import 'package:ros_flutter_gui_app/provider/them_provider.dart';
import 'package:ros_flutter_gui_app/basic/surface_motion.dart';
import 'package:ros_flutter_gui_app/basic/urdf_model.dart';
import 'package:ros_flutter_gui_app/basic/joint_telemetry.dart';
import 'package:ros_flutter_gui_app/basic/body_posture.dart';
import 'package:ros_flutter_gui_app/basic/battery_telemetry.dart';
import 'package:ros_flutter_gui_app/page/urdf_viewer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final theme = ThemeProvider();
  await theme.ready;
  runApp(
    ChangeNotifierProvider(
      create: (_) => theme,
      child: Consumer<ThemeProvider>(
        builder: (_, provider, __) => MaterialApp(
          theme: ThemeData.light(),
          darkTheme: ThemeData.dark(),
          themeMode: provider.themeMode,
          home: const _Preview(),
        ),
      ),
    ),
  );
}

class _Preview extends StatefulWidget {
  const _Preview();
  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  final _joints = JointTelemetry();
  final _bodyPosture = BodyPostureTelemetry();
  final _motion = SurfaceMotion();
  final _battery = ValueNotifier<BatteryTelemetry?>(
    const bool.fromEnvironment('PREVIEW_CHARGING')
        ? const BatteryTelemetry(isBms: true, percentage: 50, chargeState: BatteryChargeState.charging)
        : null,
  );
  Timer? _motionTimer;
  double _walking = 0;
  @override
  void initState() {
    super.initState();
    _motionTimer = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => _motion.receiveVelocity(_walking, 0),
    );
  }

  int _poseTime = 0;
  String _kind = const String.fromEnvironment('PREVIEW_KIND', defaultValue: 't1');
  bool _lying = false;
  late Future<UrdfModel> _model = UrdfModel.load(_kind);
  @override
  void dispose() {
    _joints.dispose();
    _bodyPosture.dispose();
    _motionTimer?.cancel();
    _motion.dispose();
    _battery.dispose();
    super.dispose();
  }

  void _pose() {
    if (_kind == 'q1') {
      // Offline feedback fixture: Q1 lies with extended legs.
      for (var i = 0; i <= 5; i++) {
        _bodyPosture.receive({
          'posture': {
            'roll': _lying ? 0.24 : 0.0,
            'pitch': _lying ? -1.4081 : 0.0,
          },
        }, at: Duration(milliseconds: _poseTime));
        _poseTime += 100;
      }
      return;
    }
    _joints.receive({
      'name': [
        for (final leg in ['FL', 'FR', 'RL', 'RR']) ...[
          '${leg}_HIP_PITCH_Joint',
          '${leg}_KNEE_Joint',
        ],
      ],
      'position': [
        for (var leg = 0; leg < 4; leg++) ...[
          _lying ? -1.4 : 0.0,
          _lying ? 2.8 : 0.0,
        ],
      ],
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      children: [
        Positioned.fill(
          child: FutureBuilder<UrdfModel>(
            future: _model,
            builder: (_, snapshot) => snapshot.hasData
                ? UrdfViewer(
                    key: ValueKey(_kind),
                    model: snapshot.data!,
                    joints: _joints,
                    bodyPosture: _kind == 'q1' ? _bodyPosture : null,
                    motion: _motion,
                    battery: _battery,
                  )
                : const Center(child: CircularProgressIndicator()),
          ),
        ),
        Positioned(
          right: 16,
          top: 70,
          child: Row(
            children: [
              IconButton(
                onPressed: () => setState(() {
                  _battery.value = _battery.value == null
                      ? const BatteryTelemetry(isBms: true, percentage: 50, chargeState: BatteryChargeState.charging)
                      : null;
                }),
                icon: Icon(Icons.bolt, color: _battery.value == null ? null : Colors.green),
                tooltip: '充电预览',
              ),
              TextButton(
                onPressed: () => setState(() {
                  _kind = _kind == 't1' ? 'q1' : 't1';
                  _joints.clear();
                  _bodyPosture.clear();
                  _lying = false;
                  _model = UrdfModel.load(_kind);
                }),
                child: Text(_kind.toUpperCase()),
              ),
              TextButton(
                onPressed: () {
                  setState(() => _lying = !_lying);
                  _pose();
                },
                child: Text(
                  _lying
                      ? '站立'
                      : _kind == 'q1'
                      ? '躺下'
                      : '趴下',
                ),
              ),
              IconButton(
                onPressed: () =>
                    setState(() => _walking = _walking == 0.65 ? 0 : 0.65),
                icon: const Icon(Icons.arrow_upward),
                tooltip: '前进预览',
              ),
              IconButton(
                onPressed: () =>
                    setState(() => _walking = _walking == -0.65 ? 0 : -0.65),
                icon: const Icon(Icons.arrow_downward),
                tooltip: '后退预览',
              ),
            ],
          ),
        ),
        if (_battery.value != null)
          Positioned(
            right: 16,
            top: 125,
            child: SizedBox(
              width: 220,
              child: Row(children: [
                Text('${_battery.value!.percentage?.round() ?? 50}%'),
                Expanded(child: Slider(
                  value: _battery.value!.percentage ?? 50,
                  min: 0, max: 100, divisions: 10,
                  onChanged: (value) => setState(() {
                    _battery.value = BatteryTelemetry(isBms: true,
                      percentage: value,
                      chargeState: value == 100 ? BatteryChargeState.full : BatteryChargeState.charging);
                  }),
                )),
              ]),
            ),
          ),
      ],
    ),
  );
}
