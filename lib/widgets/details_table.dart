import 'package:material_ui/material_ui.dart';

/// Values after their label, such as when a request came.
class DetailsTable extends StatelessWidget {
  final List<(String label, Widget value)> rows;

  const DetailsTable({super.key, required this.rows});

  @override
  Widget build(BuildContext context) {
    final labelStyle = TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Table(
      columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
      // a value taller than its text, such as one with a button, keeps its
      // text in line with the label
      defaultVerticalAlignment: TableCellVerticalAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        for (final (i, (label, value)) in rows.indexed)
          TableRow(
            children: [
              Padding(
                padding: EdgeInsetsDirectional.only(
                  end: 16,
                  bottom: i < rows.length - 1 ? 12 : 0,
                ),
                child: Text(label, style: labelStyle),
              ),
              Padding(
                padding: EdgeInsets.only(bottom: i < rows.length - 1 ? 12 : 0),
                child: value,
              ),
            ],
          ),
      ],
    );
  }
}
