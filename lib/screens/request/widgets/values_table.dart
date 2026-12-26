import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/widgets/border_area_view.dart';

const monospace = TextStyle(
  fontFamily: 'monospace',
  fontFamilyFallback: ['Menlo', 'Consolas', 'Courier'],
);

/// A row of a [ValuesTable].
class ValuesRow {
  final String? label;
  final List<String> values;

  /// The values [values] replace, struck through above them, such as the
  /// former value of a profile field.
  final List<String> replaced;

  /// The whole row is left out, such as a tag the signed event will not have.
  final bool isStruck;

  /// Under the values, such as why the row is struck.
  final String? note;

  /// [note] warns of a loss.
  final bool isWarning;

  const ValuesRow(
    this.label,
    this.values, {
    this.replaced = const [],
    this.isStruck = false,
    this.note,
    this.isWarning = false,
  });
}

/// Too long to show whole and not a text to read, which has spaces, such as a
/// signature or a certificate.
final _opaqueValue = RegExp(r'^[!-~]{200,}$');

/// Rows of values, each value on its own line after the label of its row,
/// such as the tags of an event.
class ValuesTable extends StatefulWidget {
  final List<ValuesRow> rows;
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
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final mutedColor = theme.colorScheme.onSurfaceVariant;
    final labelStyle = monospace.copyWith(color: mutedColor);

    TextStyle? style(TextStyle? base, bool isStruck) => isStruck
        ? (base ?? const TextStyle()).copyWith(
            decoration: TextDecoration.lineThrough,
            color: mutedColor,
          )
        : base;

    Widget value(String value, bool isStruck) => value.isEmpty
        // a placeholder, left out of the text copied
        ? SelectionContainer.disabled(
            child: Text(
              l10n.emptyValue,
              style: TextStyle(fontStyle: FontStyle.italic, color: mutedColor),
            ),
          )
        : _opaqueValue.hasMatch(value)
        ? _FoldedValue(value, style: style(widget.valueStyle, isStruck))
        : Text(value, style: style(widget.valueStyle, isStruck));

    Widget values(ValuesRow row) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      // A gap, so that a value wrapped on two lines reads as one.
      spacing: 6,
      children: [
        for (final replaced in row.replaced) value(replaced, true),
        for (final rowValue in row.values) value(rowValue, row.isStruck),
        if (row.note case final note?)
          Text(
            note,
            style: theme.textTheme.bodySmall?.copyWith(
              color: row.isWarning ? theme.colorScheme.error : mutedColor,
            ),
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
              for (final (i, row) in widget.rows.indexed)
                TableRow(
                  children: [
                    Padding(
                      padding: EdgeInsets.only(
                        top: i == 0 ? 0 : 12,
                        right: row.label == null ? 0 : 16,
                      ),
                      child: switch (row.label) {
                        null => null,
                        final label => Text(
                          label,
                          style: style(labelStyle, row.isStruck),
                        ),
                      },
                    ),
                    Padding(
                      padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
                      child: values(row),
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

/// The first two lines of [value], and a button that shows it whole.
class _FoldedValue extends StatefulWidget {
  final String value;
  final TextStyle? style;

  const _FoldedValue(this.value, {this.style});

  @override
  State<_FoldedValue> createState() => _FoldedValueState();
}

class _FoldedValueState extends State<_FoldedValue> {
  late final _delegate = _WholeValueSelectionDelegate(() => widget.value);
  bool _isWhole = false;

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isWhole) return Text(widget.value, style: widget.style);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectionContainer(
          delegate: _delegate,
          child: Text(
            widget.value,
            style: widget.style,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        // left out of the text copied
        SelectionContainer.disabled(
          child: TextButton(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              alignment: AlignmentDirectional.centerStart,
            ),
            onPressed: () => setState(() => _isWhole = true),
            child: Text(AppLocalizations.of(context)!.seeAll),
          ),
        ),
      ],
    );
  }
}

/// Copies [wholeValue] once a part of it is selected: a selection stops at
/// the lines shown, and would cut it without a sign.
class _WholeValueSelectionDelegate extends StaticSelectionContainerDelegate {
  final String Function() wholeValue;

  _WholeValueSelectionDelegate(this.wholeValue);

  @override
  SelectedContent? getSelectedContent() => switch (super.getSelectedContent()) {
    SelectedContent(:final plainText) when plainText.isNotEmpty =>
      SelectedContent(plainText: wholeValue()),
    _ => null,
  };
}

/// The rounded area of one piece of a request.
class Box extends StatelessWidget {
  final Widget child;

  const Box({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return BorderAreaView(padding: const EdgeInsets.all(16), child: child);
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
