import 'package:flutter/material.dart';
import 'control_style.dart';

class RobotModelMenu extends StatelessWidget {
  const RobotModelMenu({
    super.key,
    required this.selection,
    required this.onSelected,
    this.onEditColors,
  });
  final String selection;
  final ValueChanged<String> onSelected;
  final ValueChanged<String>? onEditColors;

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return PopupMenuButton<String>(
      key: const ValueKey('robot-model-menu'),
      tooltip: zh ? '机器人模型与配色' : 'Robot model and colors',
      initialValue: selection,
      onSelected: (value) {
        if (value.startsWith('edit:')) {
          onEditColors?.call(value.substring(5));
        } else {
          onSelected(value);
        }
      },
      itemBuilder: (context) => [
        CheckedPopupMenuItem(
          value: 'auto',
          checked: selection == 'auto',
          child: Text(zh ? '自动识别' : 'Automatic'),
        ),
        for (final kind in ['q1', 't1'])
          PopupMenuItem(
            value: kind,
            child: Row(
              children: [
                SizedBox(
                  width: 32,
                  child: selection == kind
                      ? const Icon(Icons.check, size: 18)
                      : null,
                ),
                Expanded(child: Text(kind.toUpperCase())),
                TextButton.icon(
                  key: ValueKey('edit-$kind-colors'),
                  onPressed: onEditColors == null
                      ? null
                      : () => Navigator.of(context).pop('edit:$kind'),
                  icon: const Icon(Icons.palette_outlined, size: 18),
                  label: Text(zh ? '编辑配色' : 'Edit colors'),
                ),
              ],
            ),
          ),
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
          Icons.smart_toy_outlined,
          size: 20,
          color: controlForeground(context),
        ),
      ),
    );
  }
}
