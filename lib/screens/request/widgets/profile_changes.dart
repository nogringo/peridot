import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/request/widgets/values_table.dart';

enum FieldChange { unchanged, added, changed, erased }

typedef ProfileField = ({
  String key,
  String before,
  String after,
  FieldChange change,
});

/// The fields of a kind 0 content, [after], next to those of the profile it
/// replaces, [before]: the fields of [after] in their order, then those only
/// [before] has, which signing erases.
List<ProfileField> profileChanges(Map before, Map after) => [
  for (final key in {...after.keys, ...before.keys})
    _field('$key', fieldText(before[key]), fieldText(after[key])),
];

ProfileField _field(String key, String before, String after) => (
  key: key,
  before: before,
  after: after,
  change: switch ((before, after)) {
    _ when before == after => FieldChange.unchanged,
    ('', _) => FieldChange.added,
    (_, '') => FieldChange.erased,
    _ => FieldChange.changed,
  },
);

/// What a kind 0 changes in the profile of the account, the fields it keeps
/// folded away.
class ProfileChanges extends StatefulWidget {
  final List<ProfileField> fields;

  const ProfileChanges({super.key, required this.fields});

  @override
  State<ProfileChanges> createState() => _ProfileChangesState();
}

class _ProfileChangesState extends State<ProfileChanges> {
  bool _showsUnchanged = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final changed = [
      for (final field in widget.fields)
        if (field.change != FieldChange.unchanged) field,
    ];
    final unchanged = [
      for (final field in widget.fields)
        if (field.change == FieldChange.unchanged) field,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (changed.isEmpty)
          Text(
            l10n.noProfileChanges,
            style: Theme.of(context).textTheme.bodyLarge,
          )
        else
          ValuesTable(rows: [for (final field in changed) _row(l10n, field)]),
        if (unchanged.isNotEmpty) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Semantics(
              expanded: _showsUnchanged,
              child: TextButton.icon(
                onPressed: () =>
                    setState(() => _showsUnchanged = !_showsUnchanged),
                icon: Icon(
                  _showsUnchanged ? Icons.expand_less : Icons.expand_more,
                ),
                label: Text(l10n.unchangedFields(unchanged.length)),
              ),
            ),
          ),
          if (_showsUnchanged)
            ValuesTable(
              rows: [
                for (final field in unchanged)
                  ValuesRow(field.key, [field.after]),
              ],
            ),
        ],
      ],
    );
  }

  static ValuesRow _row(AppLocalizations l10n, ProfileField field) =>
      switch (field.change) {
        FieldChange.erased => ValuesRow(
          field.key,
          const [],
          replaced: [field.before],
          note: l10n.fieldErasedWhenSigned,
          isWarning: true,
        ),
        FieldChange.changed => ValuesRow(
          field.key,
          [field.after],
          replaced: [field.before],
        ),
        _ => ValuesRow(field.key, [field.after]),
      };
}
