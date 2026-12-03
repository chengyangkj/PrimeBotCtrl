import 'package:flutter/material.dart';
import 'control_style.dart';

class RobotViewModeButton extends StatelessWidget {
  const RobotViewModeButton({
    super.key,
    required this.fixed,
    required this.onPressed,
  });
  final bool fixed;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('robot-view-mode-toggle'),
    tooltip: fixed ? '固定视角 · 遥控时回到背后' : '自由视角',
    style: IconButton.styleFrom(
      backgroundColor: controlSurface(context),
      foregroundColor: controlForeground(context),
      side: BorderSide(color: controlBorder(context).withValues(alpha: 0.5)),
      minimumSize: const Size(36, 36),
      iconSize: 20,
    ),
    icon: Icon(fixed ? Icons.lock_outline : Icons.open_with),
    onPressed: onPressed,
  );
}
