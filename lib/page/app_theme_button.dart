import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ros_flutter_gui_app/provider/them_provider.dart';
import 'control_style.dart';

class AppThemeButton extends StatelessWidget {
  const AppThemeButton({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ThemeProvider?>();
    final mode = provider?.themeMode ?? ThemeMode.system;
    final label = switch (mode) {
      ThemeMode.system => '自动（跟随系统）',
      ThemeMode.dark => '暗色',
      ThemeMode.light => '亮色',
    };
    final next = switch (mode) {
      ThemeMode.system => '暗色',
      ThemeMode.dark => '亮色',
      ThemeMode.light => '自动（跟随系统）',
    };
    return IconButton(
      key: const ValueKey('robot-appearance-toggle'),
      tooltip: '主题：$label，点击切换为$next',
      style: IconButton.styleFrom(
        backgroundColor: controlSurface(context),
        foregroundColor: controlForeground(context),
        side: BorderSide(color: controlBorder(context).withValues(alpha: 0.5)),
        minimumSize: const Size(36, 36),
        iconSize: 20,
      ),
      icon: Icon(switch (mode) {
        ThemeMode.system => Icons.brightness_auto_outlined,
        ThemeMode.dark => Icons.dark_mode_outlined,
        ThemeMode.light => Icons.light_mode_outlined,
      }),
      onPressed: provider == null ? null : () => provider.cycleThemeMode(),
    );
  }
}
