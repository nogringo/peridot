import 'dart:convert';

/// A line of indented JSON: its [body] wraps under itself, after the [prefix].
class CodeLine {
  final String prefix;
  final String body;

  const CodeLine(this.body, {this.prefix = ''});

  @override
  String toString() => '$prefix$body';
}

/// Pretty prints [value] with an array of plain values, such as a Nostr tag,
/// on a single line.
List<CodeLine> jsonLines(Object? value) {
  final lines = <CodeLine>[];
  _write(lines, value, indent: '', key: '', suffix: '');
  return lines;
}

void _write(
  List<CodeLine> lines,
  Object? value, {
  required String indent,
  required String key,
  required String suffix,
}) {
  final prefix = '$indent$key';
  final inner = '$indent  ';

  if (value is Map && value.isNotEmpty) {
    lines.add(CodeLine('{', prefix: prefix));
    final entries = value.entries.toList();
    for (final (i, entry) in entries.indexed) {
      _write(
        lines,
        entry.value,
        indent: inner,
        key: '${jsonEncode('${entry.key}')}: ',
        suffix: i < entries.length - 1 ? ',' : '',
      );
    }
    lines.add(CodeLine('}$suffix', prefix: indent));
  } else if (value is List && !value.every(_isPlain)) {
    lines.add(CodeLine('[', prefix: prefix));
    for (final (i, item) in value.indexed) {
      _write(
        lines,
        item,
        indent: inner,
        key: '',
        suffix: i < value.length - 1 ? ',' : '',
      );
    }
    lines.add(CodeLine(']$suffix', prefix: indent));
  } else {
    lines.add(CodeLine('${_inline(value)}$suffix', prefix: prefix));
  }
}

bool _isPlain(Object? value) => value is! Map && value is! List;

String _inline(Object? value) =>
    value is List ? '[${value.map(jsonEncode).join(', ')}]' : jsonEncode(value);
