import 'package:material_ui/material_ui.dart';
import 'package:peridot/screens/request/widgets/values_table.dart';
import 'package:peridot/utils/json_lines.dart';

/// Monospace [lines] that wrap with a hanging indent, selectable across lines.
class CodeLines extends StatefulWidget {
  final List<CodeLine> lines;

  const CodeLines({super.key, required this.lines});

  @override
  State<CodeLines> createState() => _CodeLinesState();
}

class _CodeLinesState extends State<CodeLines> {
  final _delegate = LineBreakSelectionDelegate();

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: SelectionArea(
        child: SelectionContainer(
          delegate: _delegate,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final line in widget.lines) _Line(line)],
          ),
        ),
      ),
    );
  }
}

class _Line extends StatefulWidget {
  final CodeLine line;

  const _Line(this.line);

  @override
  State<_Line> createState() => _LineState();
}

class _LineState extends State<_Line> {
  // One selectable per line, for LineBreakSelectionDelegate.
  final _delegate = StaticSelectionContainerDelegate();

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SelectionContainer(
      delegate: _delegate,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.line.prefix.isNotEmpty)
            Text(widget.line.prefix, style: monospace),
          Expanded(child: Text(widget.line.body, style: monospace)),
        ],
      ),
    );
  }
}
