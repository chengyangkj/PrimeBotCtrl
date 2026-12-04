import 'dart:convert';

enum LineDiffKind { context, removal, addition }

class LineDiffLine {
  const LineDiffLine(this.kind, this.text, this.oldLine, this.newLine);
  final LineDiffKind kind;
  final String text;
  final int? oldLine, newLine;
  String get marker => switch (kind) {
    LineDiffKind.context => ' ',
    LineDiffKind.removal => '-',
    LineDiffKind.addition => '+',
  };
}

List<LineDiffLine> lineDiff(String before, String after, {int startLine = 1}) {
  final old = const LineSplitter().convert(before);
  final next = const LineSplitter().convert(after);
  final operations = <(LineDiffKind, String)>[];
  // Bound synchronous work for unusually large review blocks.
  if (old.length * next.length > 200000) {
    var prefix = 0, suffix = 0;
    while (prefix < old.length &&
        prefix < next.length &&
        old[prefix] == next[prefix]) {
      prefix++;
    }
    while (suffix < old.length - prefix &&
        suffix < next.length - prefix &&
        old[old.length - 1 - suffix] == next[next.length - 1 - suffix]) {
      suffix++;
    }
    operations.addAll(
      old.take(prefix).map((line) => (LineDiffKind.context, line)),
    );
    operations.addAll(
      old
          .sublist(prefix, old.length - suffix)
          .map((line) => (LineDiffKind.removal, line)),
    );
    operations.addAll(
      next
          .sublist(prefix, next.length - suffix)
          .map((line) => (LineDiffKind.addition, line)),
    );
    operations.addAll(
      old.skip(old.length - suffix).map((line) => (LineDiffKind.context, line)),
    );
  } else {
    final lcs = List.generate(
      old.length + 1,
      (_) => List.filled(next.length + 1, 0),
    );
    for (var i = old.length - 1; i >= 0; i--) {
      for (var j = next.length - 1; j >= 0; j--) {
        lcs[i][j] = old[i] == next[j]
            ? 1 + lcs[i + 1][j + 1]
            : lcs[i + 1][j] >= lcs[i][j + 1]
            ? lcs[i + 1][j]
            : lcs[i][j + 1];
      }
    }
    var i = 0, j = 0;
    while (i < old.length || j < next.length) {
      if (i < old.length && j < next.length && old[i] == next[j]) {
        operations.add((LineDiffKind.context, old[i++]));
        j++;
      } else if (i < old.length &&
          (j == next.length || lcs[i + 1][j] >= lcs[i][j + 1])) {
        operations.add((LineDiffKind.removal, old[i++]));
      } else {
        operations.add((LineDiffKind.addition, next[j++]));
      }
    }
  }
  var oldLine = startLine, newLine = startLine;
  return operations
      .map(
        (operation) => switch (operation.$1) {
          LineDiffKind.context => LineDiffLine(
            operation.$1,
            operation.$2,
            oldLine++,
            newLine++,
          ),
          LineDiffKind.removal => LineDiffLine(
            operation.$1,
            operation.$2,
            oldLine++,
            null,
          ),
          LineDiffKind.addition => LineDiffLine(
            operation.$1,
            operation.$2,
            null,
            newLine++,
          ),
        },
      )
      .toList();
}
