import 'package:flutter/material.dart';
import 'control_style.dart';

class RobotSceneLoading extends StatelessWidget {
  const RobotSceneLoading({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = dark ? const Color(0xff9ac8d4) : const Color(0xff466a87);
    return ColoredBox(
      color: dark ? const Color(0xff101318) : const Color(0xffedf3f8),
      child: Center(
        child: SizedBox(
          width: 240,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      accent.withValues(alpha: 0.16),
                      accent.withValues(alpha: 0.02),
                    ],
                  ),
                  border: Border.all(color: accent.withValues(alpha: 0.20)),
                ),
                child: Icon(Icons.smart_toy_outlined, size: 40, color: accent),
              ),
              const SizedBox(height: 22),
              Text(
                label,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: controlMutedForeground(context),
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 18),
              LinearProgressIndicator(
                color: accent,
                backgroundColor: accent.withValues(alpha: 0.10),
                minHeight: 3,
                borderRadius: BorderRadius.circular(3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
