import 'package:flutter_test/flutter_test.dart';
import 'package:ros_flutter_gui_app/basic/line_diff.dart';

void main() {
  test(
    'unified lines retain context and show only the placeholder replacement',
    () {
      const before = r'''- topic_name: /aima/hal/joint/state
  enable_backends:
  - ${TOPIC_ENABLE_BACKENDS}
  queue_size: 20
''';
      const after = '''- topic_name: /aima/hal/joint/state
  enable_backends:
  - iceoryx
  - ros2
  queue_size: 20
''';
      final lines = lineDiff(before, after, startLine: 100);
      expect(
        lines
            .where((line) => line.kind == LineDiffKind.removal)
            .map((line) => line.text),
        [r'  - ${TOPIC_ENABLE_BACKENDS}'],
      );
      expect(
        lines
            .where((line) => line.kind == LineDiffKind.addition)
            .map((line) => line.text),
        ['  - iceoryx', '  - ros2'],
      );
      expect(lines.first.oldLine, 100);
      expect(lines.last.newLine, 104);
      expect(
        lines
                .where((line) => line.kind != LineDiffKind.addition)
                .map((line) => line.text)
                .join('\n') +
            '\n',
        before,
      );
      expect(
        lines
                .where((line) => line.kind != LineDiffKind.removal)
                .map((line) => line.text)
                .join('\n') +
            '\n',
        after,
      );
    },
  );
  test('unchanged content has no additions or removals', () {
    final lines = lineDiff('a\nb\n', 'a\nb\n');
    expect(lines.every((line) => line.kind == LineDiffKind.context), true);
  });
  test('large blocks preserve both versions while bounding memory', () {
    final before = List.generate(500, (i) => 'line $i').join('\n');
    final after = before.replaceFirst('line 250', 'changed');
    final lines = lineDiff(before, after);
    expect(
      lines
          .where((line) => line.kind != LineDiffKind.addition)
          .map((line) => line.text)
          .join('\n'),
      before,
    );
    expect(
      lines
          .where((line) => line.kind != LineDiffKind.removal)
          .map((line) => line.text)
          .join('\n'),
      after,
    );
  });
}
