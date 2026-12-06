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

  /// The indexes of the [rows] to strike through, each with [struckNote] under
  /// its values, such as the tags left out of the signed event.
  final Set<int> struckRows;
  final String? struckNote;

  const ValuesTable({
    super.key,
    required this.rows,
    this.valueStyle,
    this.struckRows = const {},
    this.struckNote,
  });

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
    final mutedColor = theme.colorScheme.onSurfaceVariant;
    final labelStyle = monospace.copyWith(
      color: theme.colorScheme.primary,
      fontWeight: FontWeight.bold,
    );
    final struckNote = widget.struckNote;

    TextStyle? style(TextStyle? base, bool isStruck) => isStruck
        ? (base ?? const TextStyle()).copyWith(
            decoration: TextDecoration.lineThrough,
            color: mutedColor,
          )
        : base;

    Widget values(List<String> values, bool isStruck) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      // A gap, so that a value wrapped on two lines reads as one.
      spacing: 6,
      children: [
        for (final value in values)
          Text(value, style: style(widget.valueStyle, isStruck)),
        if (isStruck && struckNote != null)
          Text(
            struckNote,
            style: theme.textTheme.bodySmall?.copyWith(color: mutedColor),
          ),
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
                          : Text(
                              label,
                              style: style(
                                labelStyle,
                                widget.struckRows.contains(i),
                              ),
                            ),
                    ),
                    Padding(
                      padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
                      child: values(rowValues, widget.struckRows.contains(i)),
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
