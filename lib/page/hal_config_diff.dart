import 'dart:convert';
import 'package:flutter/material.dart';
import '../basic/line_diff.dart';
import '../service/robot_preflight_service.dart';

class HalConfigurationDiff extends StatelessWidget {
  const HalConfigurationDiff({required this.plan});
  final HalConfigurationPlan plan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final lines = lineDiff(plan.before, plan.after, startLine: plan.startLine);
    final oldCount = const LineSplitter().convert(plan.before).length;
    final newCount = const LineSplitter().convert(plan.after).length;
    const style = TextStyle(fontFamily: 'monospace', fontSize: 12);
    return Container(
      key: const ValueKey('hal-config-diff'),
      width: double.infinity,
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: theme.colorScheme.surfaceContainerLow,
            padding: const EdgeInsets.all(8),
            child: SelectableText(
              '--- ${plan.path}\n+++ ${plan.path}\n@@ -${plan.startLine},$oldCount +${plan.startLine},$newCount @@',
              style: style,
            ),
          ),
          for (var i = 0; i < lines.length; i++)
            Container(
              key: ValueKey('hal-diff-line-$i'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              color: switch (lines[i].kind) {
                LineDiffKind.removal =>
                  dark ? const Color(0xff3a2025) : const Color(0xffffeef0),
                LineDiffKind.addition =>
                  dark ? const Color(0xff173525) : const Color(0xffe6ffed),
                LineDiffKind.context => theme.colorScheme.surface,
              },
              child: SelectableText(
                '${(lines[i].oldLine?.toString() ?? '').padLeft(4)} ${(lines[i].newLine?.toString() ?? '').padLeft(4)} ${lines[i].marker} ${lines[i].text}',
                style: style.copyWith(
                  color: switch (lines[i].kind) {
                    LineDiffKind.removal =>
                      dark ? const Color(0xffffa8b5) : const Color(0xffa71d32),
                    LineDiffKind.addition =>
                      dark ? const Color(0xff8be9a8) : const Color(0xff116329),
                    LineDiffKind.context => theme.colorScheme.onSurface,
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}
