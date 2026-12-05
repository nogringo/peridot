import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:material_ui/material_ui.dart';

const monospace = TextStyle(
  fontFamily: 'monospace',
  fontFamilyFallback: ['Menlo', 'Consolas', 'Courier'],
);

/// Rows of values, each value on its own line after the label of its row,
/// such as the tags of an event.
class ValuesTable extends StatefulWidget {
  final List<(String? label, List<String> values)> rows;
  final TextStyle? valueStyle;

  const ValuesTable({super.key, required this.rows, this.valueStyle});

  @override
  State<ValuesTable> createState() => _ValuesTableState();
}

class _ValuesTableState extends State<ValuesTable> {
  final _delegate = LineBreakSelectionDelegate();

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelStyle = monospace.copyWith(
      color: theme.colorScheme.primary,
      fontWeight: FontWeight.bold,
    );

    Widget values(List<String> values) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      // A gap, so that a value wrapped on two lines reads as one.
      spacing: 6,
      children: [
        for (final value in values) Text(value, style: widget.valueStyle),
      ],
    );

    return Box(
      child: SelectionArea(
        child: SelectionContainer(
          delegate: _delegate,
          child: Table(
            columnWidths: const {
              0: IntrinsicColumnWidth(),
              1: FlexColumnWidth(),
            },
            children: [
              for (final (i, (label, rowValues)) in widget.rows.indexed)
                TableRow(
                  children: [
                    Padding(
                      padding: EdgeInsets.only(
                        top: i == 0 ? 0 : 12,
                        right: label == null ? 0 : 16,
                      ),
                      child: label == null
                          ? null
                          : Text(label, style: labelStyle),
                    ),
                    Padding(
                      padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
                      child: values(rowValues),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The rounded area of one piece of a request.
class Box extends StatelessWidget {
  final Widget child;

  const Box({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }
}

/// SelectionArea glues the text of its children: put a line break between them.
class LineBreakSelectionDelegate extends StaticSelectionContainerDelegate {
  @override
  SelectedContent? getSelectedContent() {
    final lines = [
      for (final selectable in selectables)
        if (selectable.getSelectedContent()
            case SelectedContent(:final plainText) when plainText.isNotEmpty)
          plainText,
    ];
    if (lines.isEmpty) return null;
    return SelectedContent(plainText: lines.join('\n'));
  }
}
