import 'dart:async';
import 'control_toast.dart';
import 'control_style.dart';
import '../service/app_remote_controller.dart';
import 'package:ros_flutter_gui_app/service/action_tap_gate.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ros_flutter_gui_app/basic/mc_action.dart';
import 'package:ros_flutter_gui_app/basic/robot_identity.dart';
import 'package:ros_flutter_gui_app/generated/robot_interfaces/aimdk_msgs.dart'
    as aimdk;

List<RobotMove> _visibleMoves(List<RobotMove> moves) => moves
    .where(
      (move) => !move.symbol.contains('MIMIC') && !move.label.contains('模仿'),
    )
    .toList();

class McActionMenu extends StatefulWidget {
  const McActionMenu({
    super.key,
    required this.loadActions,
    required this.readCurrent,
    required this.sendAction,
    this.onOpenChanged,
    this.readIdentity,
    this.liveState,
    this.remote,
  });
  final Future<List<RobotMove>> Function() loadActions;
  final Future<aimdk.McActionInfo> Function() readCurrent;
  final Future<McActionFeedback> Function(RobotMove) sendAction;
  final ValueChanged<bool>? onOpenChanged;
  final Future<RobotIdentity> Function()? readIdentity;
  final ValueListenable<aimdk.McCommonState?>? liveState;
  final AppRemoteController? remote;
  @override
  State<McActionMenu> createState() => _McActionMenuState();
}

class _McActionMenuState extends State<McActionMenu> {
  List<RobotMove> _moves = [];
  RobotIdentity _identity = const RobotIdentity();
  aimdk.McActionInfo? _current;
  bool _loading = false, _collapsed = false;
  RobotMove? _sending;
  bool _loadErrorShown = false;
  bool _replacing = false;
  List<String> _savedSlots = [];
  String get _layoutKey => 'mcSkillSlots.${_identity.family.name}';
  final _tapGate = ActionTapGate();
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    _current = widget.liveState?.value?.actionInfo;
    _collapsed = widget.remote?.phase == RemotePhase.driving;
    widget.remote?.addListener(_onRemote);
    widget.liveState?.addListener(_onLiveState);
    unawaited(_load());
    _timer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_moves.isEmpty) {
        unawaited(_load());
      } else {
        unawaited(_read());
      }
    });
  }

  @override
  void didUpdateWidget(covariant McActionMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.remote != widget.remote) {
      oldWidget.remote?.removeListener(_onRemote);
      widget.remote?.addListener(_onRemote);
      _onRemote();
    }
    if (oldWidget.liveState != widget.liveState) {
      oldWidget.liveState?.removeListener(_onLiveState);
      widget.liveState?.addListener(_onLiveState);
      _current = widget.liveState?.value?.actionInfo;
    }
  }

  void _onRemote() {
    if (mounted && widget.remote?.phase == RemotePhase.driving && !_collapsed) {
      setState(() => _collapsed = true);
    }
  }

  void _onLiveState() {
    if (mounted) setState(() => _current = widget.liveState?.value?.actionInfo);
  }

  @override
  void dispose() {
    widget.liveState?.removeListener(_onLiveState);
    widget.remote?.removeListener(_onRemote);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _read() async {
    if (widget.liveState != null) {
      _onLiveState();
      return;
    }
    if (_sending != null || _loading) return;
    try {
      final state = await widget.readCurrent();
      if (mounted) setState(() => _current = state);
    } catch (_) {
      if (mounted) setState(() => _current = null);
    }
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final moves = await widget.loadActions();
      var identity = RobotIdentity.detect(moves: moves);
      try {
        if (widget.readIdentity != null) {
          final info = await widget.readIdentity!();
          identity = RobotIdentity.detect(
            series: info.series,
            name: info.name,
            moves: moves,
          );
        }
      } catch (_) {}
      List<String> saved = [];
      try {
        final prefs = await SharedPreferences.getInstance();
        saved =
            prefs.getStringList('mcSkillSlots.${identity.family.name}') ?? [];
        final migrationKey =
            'mcSkillSlots.${identity.family.name}.displayPresetsV2';
        if (identity.family == RobotFamily.qSeries &&
            !prefs.containsKey(migrationKey) &&
            moves.any((move) => move.key == '1010:LIE_FACE_UP') &&
            moves.any((move) => move.key == '1001:STORE_DEFAULT')) {
          const replacements = {
            '1012:BIPED_BLIND_TERRAIN': '1010:LIE_FACE_UP',
            '1009:LIE_FACE_DOWN': '1001:STORE_DEFAULT',
            '1008:LYING_DEFAULT': '1001:STORE_DEFAULT',
          };
          final used = <String>{};
          saved = [
            for (final key in saved)
              if (used.add(replacements[key] ?? key))
                replacements[key] ?? key
              else
                '',
          ];
          await prefs.setStringList(
            'mcSkillSlots.${identity.family.name}',
            saved,
          );
          await prefs.setBool(migrationKey, true);
        }
      } catch (_) {}
      if (mounted) {
        setState(() {
          _moves = _visibleMoves(moves);
          _identity = identity;
          _savedSlots = saved;
          _loadErrorShown = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _moves = []);
        if (!_loadErrorShown) showControlToast(context, '读取动作失败：$error');
        _loadErrorShown = true;
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    if (mounted) await _read();
  }

  Future<void> _send(RobotMove move) async {
    if (_sending != null || _loading || _replacing) return;
    if (!_tapGate.confirm(move.key)) {
      showControlToast(
        context,
        move.id == 2 ? '再次点击「阻尼模式」确认，机器人可能摔倒，请先扶稳。' : '再次点击「${move.label}」确认切换',
      );
      return;
    }
    setState(() => _sending = move);
    try {
      if (!mounted) return;
      final result = await widget.sendAction(move);
      if (mounted) {
        showControlToast(context, result.message);
      }
    } catch (error) {
      if (mounted) {
        showControlToast(context, '$error');
      }
    } finally {
      if (mounted) {
        setState(() {
          _sending = null;
        });
      }
    }
    if (mounted) await _read();
  }

  Future<void> _all() async {
    _tapGate.clear();
    widget.onOpenChanged?.call(true);
    try {
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (context) {
          Widget sheet(aimdk.McActionInfo? current) => _AllMovesSheet(
            moves: _moves,
            identity: _identity,
            loadActions: widget.loadActions,
            sendAction: widget.sendAction,
            current: current,
          );
          if (widget.liveState == null) return sheet(_current);
          return ValueListenableBuilder<aimdk.McCommonState?>(
            valueListenable: widget.liveState!,
            builder: (context, state, _) => sheet(state?.actionInfo),
          );
        },
      );
    } finally {
      widget.onOpenChanged?.call(false);
    }
    if (mounted) await _load();
  }

  Future<void> _replace(int slot) async {
    if (_loading || _sending != null || _replacing) return;
    final skills = _skills;
    if (slot >= skills.length) return;
    _tapGate.clear();
    _replacing = true;
    widget.onOpenChanged?.call(true);
    try {
      final chosen = await showModalBottomSheet<RobotMove>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (context) =>
            _SkillPicker(moves: _moves, current: skills[slot]),
      );
      if (chosen == null || !mounted || chosen.key == skills[slot].key) return;
      final other = skills.indexWhere((move) => move.key == chosen.key);
      if (other >= 0) skills[other] = skills[slot];
      skills[slot] = chosen;
      final keys = skills.map((move) => move.key).toList();
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setStringList(_layoutKey, keys))
        throw StateError('保存失败');
      if (mounted) {
        setState(() => _savedSlots = keys);
        showControlToast(context, '技能已替换为「${chosen.label}」');
      }
    } catch (error) {
      if (mounted) showControlToast(context, '替换技能失败：$error');
    } finally {
      _replacing = false;
      _tapGate.clear();
      widget.onOpenChanged?.call(false);
    }
  }

  List<RobotMove> get _defaultSkills {
    final result = <RobotMove>[];
    // Walking is the large primary key. The remaining four slots are presets.
    final presets = _identity.family == RobotFamily.qSeries
        ? [
            [1002],
            [1007],
            [1010],
            [1001],
            [201, 2],
          ]
        : [
            [1002, 102, 202],
            [1007, 101, 201],
            [1012, 103, 203],
            [1010, 1008, 110, 111],
            [1001, 201, 2],
          ];
    for (final ids in presets) {
      for (final id in ids) {
        final candidates = _moves.where(
          (move) =>
              move.id == id && !result.any((chosen) => chosen.key == move.key),
        );
        if (candidates.isNotEmpty) {
          result.add(candidates.first);
          break;
        }
      }
    }
    for (final move in _moves.where((move) => move.common)) {
      if (result.length >= 5) break;
      if (!result.any((chosen) => chosen.key == move.key)) result.add(move);
    }
    for (final move in _moves) {
      if (result.length >= 5) break;
      if (!result.any((chosen) => chosen.key == move.key)) result.add(move);
    }
    return result.take(5).toList();
  }

  List<RobotMove> get _skills {
    final defaults = _defaultSkills;
    final result = List<RobotMove?>.filled(defaults.length, null);
    final used = <String>{};
    for (var i = 0; i < result.length && i < _savedSlots.length; i++) {
      for (final move in _moves) {
        if (move.key == _savedSlots[i] && used.add(move.key)) {
          result[i] = move;
          break;
        }
      }
    }
    for (var i = 0; i < result.length; i++) {
      if (result[i] != null) continue;
      final preferred = defaults[i];
      if (used.add(preferred.key))
        result[i] = preferred;
      else {
        for (final move in defaults) {
          if (used.add(move.key)) {
            result[i] = move;
            break;
          }
        }
      }
    }
    return result.whereType<RobotMove>().toList();
  }

  @override
  Widget build(BuildContext context) {
    final skills = _skills;
    final portrait = MediaQuery.sizeOf(context).width < 540;
    final scale = portrait ? 0.78 : 1.0;
    // Leave the lower-right center open for the turn joystick. Skills arc
    // above and to its left instead of forming a separate cluster.
    const slots = [
      Offset(174, 42),
      Offset(97, 78),
      Offset(47, 135),
      Offset(37, 206),
      Offset(107, 224),
    ];
    return SizedBox(
      width: 270 * scale,
      height: 286 * scale,
      child: FittedBox(
        fit: BoxFit.contain,
        alignment: Alignment.bottomRight,
        child: SizedBox(
          width: 270,
          height: 286,
          child: Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                right: _collapsed ? 0 : 36,
                top: 0,
                child: IconButton.filledTonal(
                  key: const ValueKey('mc-skills-expand-toggle'),
                  tooltip: _collapsed ? '展开技能' : '收起技能',
                  onPressed: () => setState(() => _collapsed = !_collapsed),
                  style: IconButton.styleFrom(
                    backgroundColor: controlSurface(context),
                    foregroundColor: controlForeground(context),
                  ),
                  constraints: const BoxConstraints.tightFor(
                    width: 30,
                    height: 30,
                  ),
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    _collapsed ? Icons.chevron_left : Icons.chevron_right,
                    size: 20,
                  ),
                ),
              ),
              Positioned(
                right: 0,
                top: 0,
                child: AnimatedOpacity(
                  opacity: _collapsed ? 0 : 1,
                  duration: const Duration(milliseconds: 180),
                  child: ExcludeSemantics(
                    excluding: _collapsed,
                    child: IgnorePointer(
                      ignoring: _collapsed,
                      child: IconButton.filledTonal(
                        style: IconButton.styleFrom(
                          backgroundColor: controlSurface(context),
                          foregroundColor: controlForeground(context),
                          side: BorderSide(
                            color: controlBorder(
                              context,
                            ).withValues(alpha: 0.5),
                          ),
                        ),
                        key: const ValueKey('all-mc-actions'),
                        tooltip: '全部动作',
                        onPressed: _sending == null && !_loading ? _all : null,
                        constraints: const BoxConstraints.tightFor(
                          width: 30,
                          height: 30,
                        ),
                        padding: EdgeInsets.zero,
                        icon: const Icon(Icons.add, size: 19),
                      ),
                    ),
                  ),
                ),
              ),
              for (var i = 0; i < skills.length; i++)
                Positioned(
                  left: slots[i].dx,
                  top: slots[i].dy,
                  child: AnimatedOpacity(
                    opacity: _collapsed ? 0 : 1,
                    duration: const Duration(milliseconds: 180),
                    child: ExcludeSemantics(
                      excluding: _collapsed,
                      child: IgnorePointer(
                        ignoring: _collapsed,
                        child: GameSkillButton(
                          move: skills[i],
                          size: i == 0 ? 78 : 56,
                          primary: i == 0,
                          selected:
                              _current?.currentAction.value == skills[i].id,
                          busy: _sending?.key == skills[i].key,
                          onLongPress:
                              _sending != null || _loading || _replacing
                              ? null
                              : () => _replace(i),
                          onPressed: _sending != null || _loading
                              ? null
                              : () => _send(skills[i]),
                        ),
                      ),
                    ),
                  ),
                ),
              if (_loading && skills.isEmpty && !_collapsed)
                const Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class GameSkillButton extends StatelessWidget {
  const GameSkillButton({
    super.key,
    required this.move,
    required this.size,
    this.primary = false,
    this.selected = false,
    this.busy = false,
    this.onPressed,
    this.onLongPress,
  });
  final RobotMove move;
  final double size;
  final bool primary, selected, busy;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  IconData get _icon => switch (move.id) {
    1002 || 102 || 202 => Icons.directions_run,
    1007 || 101 || 201 => Icons.accessibility_new,
    1012 || 103 || 203 => Icons.terrain,
    1003 || 107 || 109 => Icons.auto_awesome,
    1008 || 1009 || 1010 || 110 || 111 => Icons.airline_seat_flat,
    1001 => Icons.unfold_less,
    2 => Icons.stop_circle_outlined,
    _ => Icons.sports_martial_arts,
  };
  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: move.label,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('mc-action-${move.key}'),
          customBorder: const CircleBorder(),
          onTap: onPressed,
          onLongPress: onLongPress,
          child: Ink(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selected
                  ? controlSelectedSurface(context)
                  : controlSurface(context),
              border: Border.all(
                color: selected
                    ? controlForeground(context)
                    : controlBorder(
                        context,
                      ).withValues(alpha: primary ? 0.8 : 0.5),
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (busy)
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: controlForeground(context),
                    ),
                  )
                else
                  Icon(
                    _icon,
                    size: primary ? 29 : 21,
                    color: controlForeground(
                      context,
                    ).withValues(alpha: onPressed == null ? 0.4 : 1),
                  ),
                const SizedBox(height: 2),
                Text(
                  move.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: primary ? 12 : 10,
                    fontWeight: primary ? FontWeight.w600 : FontWeight.w400,
                    color: onPressed == null
                        ? controlMutedForeground(context)
                        : controlForeground(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SkillPicker extends StatelessWidget {
  const _SkillPicker({required this.moves, required this.current});
  final List<RobotMove> moves;
  final RobotMove current;

  @override
  Widget build(BuildContext context) => SizedBox(
    key: const ValueKey('skill-replacement-picker'),
    height: math.min(560, MediaQuery.sizeOf(context).height * 0.8),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '替换技能 · ${current.label}',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: GridView.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: MediaQuery.sizeOf(context).width >= 600 ? 5 : 3,
                mainAxisExtent: 86,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
              ),
              itemCount: moves.length,
              itemBuilder: (context, index) => Center(
                child: GameSkillButton(
                  move: moves[index],
                  size: 72,
                  selected: current.key == moves[index].key,
                  onPressed: () => Navigator.pop(context, moves[index]),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _AllMovesSheet extends StatefulWidget {
  const _AllMovesSheet({
    required this.moves,
    required this.identity,
    required this.loadActions,
    required this.sendAction,
    this.current,
  });
  final List<RobotMove> moves;
  final RobotIdentity identity;
  final Future<List<RobotMove>> Function() loadActions;
  final Future<McActionFeedback> Function(RobotMove) sendAction;
  final aimdk.McActionInfo? current;
  @override
  State<_AllMovesSheet> createState() => _AllMovesSheetState();
}

class _AllMovesSheetState extends State<_AllMovesSheet> {
  late List<RobotMove> _moves = _visibleMoves(widget.moves);
  String? _sending;
  @override
  void initState() {
    super.initState();
    if (_moves.isEmpty) unawaited(_refresh());
  }

  bool _loading = false;
  final _tapGate = ActionTapGate();
  Future<void> _send(RobotMove move) async {
    if (_sending != null) return;
    if (!_tapGate.confirm(move.key)) {
      showControlToast(
        context,
        move.id == 2 ? '再次点击「阻尼模式」确认，机器人可能摔倒，请先扶稳。' : '再次点击「${move.label}」确认切换',
      );
      return;
    }
    setState(() => _sending = move.key);
    try {
      if (!mounted) return;
      final result = await widget.sendAction(move);
      if (mounted) showControlToast(context, result.message);
    } catch (error) {
      if (mounted) showControlToast(context, '$error');
    } finally {
      if (mounted) {
        setState(() {
          _sending = null;
        });
      }
    }
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    try {
      final moves = await widget.loadActions();
      if (mounted) setState(() => _moves = _visibleMoves(moves));
    } catch (error) {
      if (mounted) showControlToast(context, '$error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: math.min(560, MediaQuery.sizeOf(context).height * 0.8),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '全部动作 · ${widget.identity.displayName}',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: '刷新',
                onPressed: _loading || _sending != null ? null : _refresh,
                icon: const Icon(Icons.refresh),
              ),
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          if (_loading) const LinearProgressIndicator(),
          Expanded(
            child: _moves.isEmpty
                ? const Center(child: Text('暂无可用动作'))
                : GridView.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: MediaQuery.sizeOf(context).width >= 600
                          ? 5
                          : 3,
                      mainAxisExtent: 86,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                    ),
                    itemCount: _moves.length,
                    itemBuilder: (context, index) {
                      final move = _moves[index];
                      return Center(
                        child: GameSkillButton(
                          move: move,
                          size: 72,
                          selected:
                              widget.current?.currentAction.value == move.id,
                          busy: _sending == move.key,
                          onPressed: _sending != null || _loading
                              ? null
                              : () => _send(move),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    ),
  );
}
