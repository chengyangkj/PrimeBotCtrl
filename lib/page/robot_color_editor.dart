import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../basic/robot_colors.dart';
import '../basic/urdf_model.dart';
import '../provider/robot_color_provider.dart';
import 'control_style.dart';

String _text(BuildContext context, String zh, String en) =>
    Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

class RobotColorEditorController {
  RobotColorEditorController._(this.close, this.closed);
  final VoidCallback close;
  final Future<void> closed;
}

RobotColorEditorController? showRobotColorEditor(
  BuildContext context,
  UrdfModel model,
) {
  final provider = context.read<RobotColorProvider?>();
  if (provider == null) return null;
  final size = MediaQuery.sizeOf(context);
  final width = math.min(360.0, math.max(280.0, size.width * 0.4));
  final closed = Completer<void>();
  late final OverlayEntry entry;
  LocalHistoryEntry? history;
  void close() {
    if (closed.isCompleted) return;
    closed.complete();
    history?.remove();
    entry.remove();
    entry.dispose();
    provider.endEditing();
  }

  entry = OverlayEntry(
    builder: (context) => Positioned(
      right: 12,
      top: 12,
      bottom: 12,
      width: width,
      child: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: ChangeNotifierProvider.value(
          value: provider,
          child: RobotColorEditor(model: model, onClose: close),
        ),
      ),
    ),
  );
  history = LocalHistoryEntry(onRemove: close);
  ModalRoute.of(context)?.addLocalHistoryEntry(history);
  provider.beginEditing(width + 24);
  Overlay.of(context).insert(entry);
  return RobotColorEditorController._(close, closed.future);
}

class RobotColorButton extends StatefulWidget {
  const RobotColorButton({super.key, this.model, this.onOpen});
  final UrdfModel? model;
  final VoidCallback? onOpen;

  @override
  State<RobotColorButton> createState() => _RobotColorButtonState();
}

class _RobotColorButtonState extends State<RobotColorButton> {
  RobotColorEditorController? _sheet;

  void _open() {
    if (_sheet != null) return;
    widget.onOpen?.call();
    final sheet = showRobotColorEditor(context, widget.model!);
    if (sheet == null) return;
    _sheet = sheet;
    sheet.closed.whenComplete(() {
      if (mounted) _sheet = null;
    });
  }

  @override
  void didUpdateWidget(covariant RobotColorButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.model != oldWidget.model) {
      final sheet = _sheet;
      WidgetsBinding.instance.addPostFrameCallback((_) => sheet?.close());
    }
  }

  @override
  void dispose() {
    _sheet?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<RobotColorProvider?>();
    return IconButton(
      key: const ValueKey('robot-color-editor-toggle'),
      tooltip: _text(context, '编辑机器人配色', 'Edit robot colors'),
      style: IconButton.styleFrom(
        backgroundColor: controlSurface(context),
        foregroundColor: controlForeground(context),
        side: BorderSide(color: controlBorder(context).withValues(alpha: 0.5)),
        minimumSize: const Size(36, 36),
        iconSize: 20,
      ),
      icon: const Icon(Icons.palette_outlined),
      onPressed: provider == null || widget.model == null ? null : _open,
    );
  }
}

class RobotColorEditor extends StatefulWidget {
  const RobotColorEditor({
    super.key,
    required this.model,
    required this.onClose,
  });
  final UrdfModel model;
  final VoidCallback onClose;

  @override
  State<RobotColorEditor> createState() => _RobotColorEditorState();
}

class _RobotColorEditorState extends State<RobotColorEditor> {
  late RobotColorProvider _provider;
  late RobotColors _draft;
  late List<RobotColorPart> _parts;
  String _target = 'model';
  String? _partKey;
  bool _saving = false, _choosingPart = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _provider = context.read<RobotColorProvider>();
    _draft = _provider.colors;
    _parts = RobotColorPart.forModel(widget.model);
    _partKey = _parts.firstOrNull?.key;
  }

  RobotColorPart? get _part =>
      _parts.where((p) => p.key == _partKey).firstOrNull;

  int get _color {
    if (_target == 'part') return _draft.colorFor(_part!);
    return _parts.isEmpty ? 0xdddde3 : _draft.colorFor(_parts.first);
  }

  void _preview(RobotColors colors) {
    if (_saving) return;
    setState(() {
      _draft = colors;
      _error = null;
    });
    _provider.preview(colors);
  }

  void _change(int color) => _preview(
    _target == 'part'
        ? _draft.withPart(_partKey!, color)
        : _draft.withModelColor(color, _parts),
  );

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await _provider.save(_draft);
      if (mounted) widget.onClose();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _text(context, '保存失败，请重试', 'Could not save. Please retry.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final presets = [
      ('冰川白', 'Glacier', 0xe8edf2),
      ('深海蓝', 'Ocean', 0x2563a6),
      ('熔岩橙', 'Lava', 0xf28a36),
      ('森林绿', 'Forest', 0x4e8264),
      ('星云紫', 'Nebula', 0x8c72c4),
      ('石墨黑', 'Graphite', 0x353b43),
    ];
    final controls = SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _text(context, '拖动主屏幕模型查看配色。', 'Drag the model to inspect colors.'),
          ),
          const SizedBox(height: 12),
          Text(_text(context, '一键配色', 'Presets')),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final preset in presets)
                ActionChip(
                  avatar: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: Color(0xff000000 | preset.$3),
                      shape: BoxShape.circle,
                    ),
                  ),
                  label: Text(_text(context, preset.$1, preset.$2)),
                  onPressed: _saving
                      ? null
                      : () =>
                            _preview(_draft.withModelColor(preset.$3, _parts)),
                ),
            ],
          ),
          TextButton.icon(
            onPressed: _saving
                ? null
                : () => _preview(_draft.withModelColor(null, _parts)),
            icon: const Icon(Icons.restore),
            label: Text(_text(context, '恢复模型原色', 'Restore original colors')),
          ),
          const Divider(),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(
                value: 'model',
                label: Text(_text(context, '全身', 'Whole robot')),
              ),
              ButtonSegment(
                value: 'part',
                label: Text(_text(context, '单独部件', 'Part')),
                enabled: _parts.isNotEmpty,
              ),
            ],
            selected: {_target},
            onSelectionChanged: _saving
                ? null
                : (value) => setState(() {
                    _target = value.single;
                    _choosingPart = false;
                  }),
          ),
          const SizedBox(height: 12),
          if (_target == 'part') ...[
            InkWell(
              key: const ValueKey('robot-color-part-selector'),
              onTap: _saving
                  ? null
                  : () => setState(() => _choosingPart = !_choosingPart),
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: _text(context, 'STL 部件', 'STL part'),
                  border: const OutlineInputBorder(),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _partLabel(context, _part!),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Icon(_choosingPart ? Icons.expand_less : Icons.expand_more),
                  ],
                ),
              ),
            ),
            if (_choosingPart)
              SizedBox(
                height: 170,
                child: ListView.builder(
                  key: const ValueKey('robot-color-parts-list'),
                  itemCount: _parts.length,
                  itemBuilder: (context, index) {
                    final part = _parts[index];
                    return ListTile(
                      key: ValueKey('robot-color-part-${part.key}'),
                      dense: true,
                      selected: part.key == _partKey,
                      title: Text(
                        _partLabel(context, part),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => setState(() {
                        _partKey = part.key;
                        _choosingPart = false;
                      }),
                    );
                  },
                ),
              ),
            const SizedBox(height: 8),
            Text(
              _part!.visual.mesh,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            TextButton(
              onPressed: _saving || !_draft.parts.containsKey(_partKey)
                  ? null
                  : () => _preview(
                      _draft.withPart(
                        _partKey!,
                        _part!.visual.color & 0xffffff,
                      ),
                    ),
              child: Text(_text(context, '恢复部件原色', 'Restore part color')),
            ),
          ] else
            Text(
              _text(
                context,
                '应用到当前机器人的所有部件。',
                'Apply to every part of this robot.',
              ),
            ),
          const SizedBox(height: 8),
          IgnorePointer(
            ignoring: _saving,
            child: _ColorPicker(color: _color, onChanged: _change),
          ),
        ],
      ),
    );
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _text(context, '机器人配色', 'Robot colors'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: _text(context, '取消编辑', 'Cancel editing'),
                  onPressed: _saving ? null : widget.onClose,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Expanded(child: controls),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _saving ? null : widget.onClose,
                  child: Text(_text(context, '取消', 'Cancel')),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('save-robot-colors'),
                    onPressed: _saving ? null : _save,
                    icon: const Icon(Icons.check),
                    label: Text(
                      _text(
                        context,
                        _saving ? '保存中…' : '保存配色',
                        _saving ? 'Saving…' : 'Save colors',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _partLabel(BuildContext context, RobotColorPart part) {
  if (Localizations.localeOf(context).languageCode != 'zh') {
    return part.link;
  }
  var name = part.link.toLowerCase().replaceAll('_link', '');
  for (final entry in {
    'baselink': '躯干',
    'pelvis': '骨盆',
    'torso': '躯干',
    'head': '头部',
    'left': '左',
    'right': '右',
    'fl': '左前',
    'fr': '右前',
    'rl': '左后',
    'rr': '右后',
    'shoulder': '肩',
    'hip': '髋',
    'knee': '膝',
    'elbow': '肘',
    'ankle': '踝',
    'waist': '腰',
    'pitch': '俯仰',
    'roll': '横滚',
    'yaw': '旋转',
    'foot': '足部',
  }.entries) {
    name = name.replaceAll(entry.key, entry.value);
  }
  return name.replaceAll('_', ' ');
}

class _ColorPicker extends StatefulWidget {
  const _ColorPicker({required this.color, required this.onChanged});
  final int color;
  final ValueChanged<int> onChanged;
  @override
  State<_ColorPicker> createState() => _ColorPickerState();
}

class _ColorPickerState extends State<_ColorPicker> {
  late HSVColor _hsv;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(Color(0xff000000 | widget.color));
  }

  @override
  void didUpdateWidget(covariant _ColorPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.color != oldWidget.color &&
        (_hsv.toColor().toARGB32() & 0xffffff) != widget.color) {
      _hsv = HSVColor.fromColor(Color(0xff000000 | widget.color));
    }
  }

  void _change(HSVColor color) {
    setState(() => _hsv = color);
    widget.onChanged(color.toColor().toARGB32() & 0xffffff);
  }

  void _pick(Offset point, double diameter) {
    final delta = point - Offset(diameter / 2, diameter / 2);
    final hue = (math.atan2(delta.dy, delta.dx) * 180 / math.pi + 360) % 360;
    final saturation = (delta.distance / (diameter / 2 - 10)).clamp(0.0, 1.0);
    final base = _hsv.value < 0.05 ? _hsv.withValue(1) : _hsv;
    _change(base.withHue(hue).withSaturation(saturation));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(_text(context, '调色盘', 'Color palette')),
      const SizedBox(height: 8),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (final swatch in [
            ('黑色', 'Black', 0x000000),
            ('深灰', 'Dark gray', 0x404040),
            ('灰色', 'Gray', 0x808080),
            ('浅灰', 'Light gray', 0xc0c0c0),
            ('白色', 'White', 0xffffff),
          ])
            Tooltip(
              message: _text(context, swatch.$1, swatch.$2),
              child: InkResponse(
                key: ValueKey('robot-color-swatch-${swatch.$3}'),
                onTap: () =>
                    _change(HSVColor.fromColor(Color(0xff000000 | swatch.$3))),
                radius: 22,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xff000000 | swatch.$3),
                    border: Border.all(color: Theme.of(context).dividerColor),
                  ),
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 8),
      Center(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final diameter = math.min(210.0, constraints.maxWidth);
            return GestureDetector(
              key: const ValueKey('robot-color-wheel'),
              behavior: HitTestBehavior.opaque,
              onPanDown: (event) => _pick(event.localPosition, diameter),
              onPanUpdate: (event) => _pick(event.localPosition, diameter),
              child: CustomPaint(
                size: Size.square(diameter),
                painter: _ColorWheelPainter(_hsv),
              ),
            );
          },
        ),
      ),
      Row(
        children: [
          Text(_text(context, '明度', 'Brightness')),
          Expanded(
            child: Slider(
              key: const ValueKey('robot-color-value'),
              value: _hsv.value,
              label: '${(_hsv.value * 100).round()}%',
              onChanged: (value) => _change(_hsv.withValue(value)),
            ),
          ),
        ],
      ),
    ],
  );
}

class _ColorWheelPainter extends CustomPainter {
  const _ColorWheelPainter(this.color);
  final HSVColor color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 10;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final hues = [
      for (var i = 0; i <= 6; i++)
        HSVColor.fromAHSV(1, (i * 60).toDouble(), 1, 1).toColor(),
    ];
    canvas.drawCircle(
      center,
      radius,
      Paint()..shader = SweepGradient(colors: hues).createShader(rect),
    );
    final middle = HSVColor.fromAHSV(1, 0, 0, 1).toColor();
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [middle, middle.withValues(alpha: 0)],
        ).createShader(rect),
    );
    final angle = color.hue * math.pi / 180;
    final marker =
        center +
        Offset(math.cos(angle), math.sin(angle)) * radius * color.saturation;
    canvas.drawCircle(marker, 7, Paint()..color = color.toColor());
    canvas.drawCircle(
      marker,
      8,
      Paint()
        ..color = Colors.black54
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    canvas.drawCircle(
      marker,
      7,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _ColorWheelPainter oldDelegate) =>
      oldDelegate.color != color;
}
