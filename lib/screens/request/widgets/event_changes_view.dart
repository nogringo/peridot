import 'package:dostr_nip19/dostr_nip19.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/request/widgets/values_table.dart';
import 'package:peridot/utils/describe_rule.dart';
import 'package:peridot/utils/event_changes.dart';
import 'package:peridot/widgets/profile.dart';

/// What an event changes in the content of the version it replaces: its
/// fields when both are JSON objects, its tags when both are JSON arrays of
/// tags, such as the private items of a NIP-51 list, else its text.
class ContentChangesView extends StatelessWidget {
  final String before;
  final String after;

  const ContentChangesView({
    super.key,
    required this.before,
    required this.after,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final fieldsBefore = before.isEmpty ? const {} : decodeJsonObject(before);
    if ((fieldsBefore, decodeJsonObject(after)) case (
      final Map fieldsBefore?,
      final Map fieldsAfter?,
    )) {
      return FieldChangesView(fields: fieldChanges(fieldsBefore, fieldsAfter));
    }
    final tagsBefore = before.isEmpty
        ? const <List<String>>[]
        : decodeJsonTags(before);
    if ((tagsBefore, decodeJsonTags(after)) case (
      final tagsBefore?,
      final tagsAfter?,
    )) {
      return TagChangesView(
        changes: tagChanges(tagsBefore, tagsAfter),
        isFollowList: false,
        removesClientTag: false,
      );
    }

    final row = switch (textChange(before, after)) {
      Change.unchanged => ValuesRow(null, [after], note: l10n.unchangedValue),
      Change.added => ValuesRow(null, [after]),
      Change.changed => ValuesRow(null, [after], replaced: [before]),
      Change.erased => ValuesRow(
        null,
        const [],
        replaced: [before],
        note: l10n.erasedWhenSigned,
        isWarning: true,
      ),
    };
    return ValuesTable(
      rows: [row],
      valueStyle: Theme.of(context).textTheme.bodyLarge,
    );
  }
}

/// What an event changes in the fields of a JSON content, such as a profile,
/// the fields it keeps folded away.
class FieldChangesView extends StatelessWidget {
  final List<FieldChange> fields;

  const FieldChangesView({super.key, required this.fields});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final changed = [
      for (final field in fields)
        if (field.change != Change.unchanged) _row(l10n, field),
    ];
    final unchanged = [
      for (final field in fields)
        if (field.change == Change.unchanged)
          ValuesRow(field.key, [field.after]),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (changed.isEmpty) const _NoChanges() else ValuesTable(rows: changed),
        if (unchanged.isNotEmpty)
          UnchangedRows(
            label: l10n.unchangedFields(unchanged.length),
            rows: unchanged,
          ),
      ],
    );
  }

  static ValuesRow _row(AppLocalizations l10n, FieldChange field) =>
      switch (field.change) {
        Change.erased => ValuesRow(
          field.key,
          const [],
          replaced: [field.before],
          note: l10n.erasedWhenSigned,
          isWarning: true,
        ),
        Change.changed => ValuesRow(
          field.key,
          [field.after],
          replaced: [field.before],
        ),
        _ => ValuesRow(field.key, [field.after]),
      };
}

/// What an event changes in the tags of the version it replaces: the people
/// its `p` tags add and remove, then the other tags it adds, changes and
/// erases, the tags it keeps folded away.
class TagChangesView extends StatelessWidget {
  final List<TagChange> changes;

  /// The people added and removed are follows.
  final bool isFollowList;

  /// The signed event leaves out the client tags.
  final bool removesClientTag;

  const TagChangesView({
    super.key,
    required this.changes,
    required this.isFollowList,
    required this.removesClientTag,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final added = <String>[];
    final removed = <String>[];
    final changed = <ValuesRow>[];
    final unchanged = <ValuesRow>[];
    for (final tag in changes) {
      final isRemovedAtSigning = removesClientTag && isClientTag(tag.after);
      switch ((tag.change, _personOf(tag.before), _personOf(tag.after))) {
        case (Change.added, _, final person?):
          added.add(person);
        case (Change.erased, final person?, _):
          removed.add(person);
        case (Change.unchanged, _, _) when !isRemovedAtSigning:
          unchanged.add(
            ValuesRow(
              tag.after.first,
              tag.after.sublist(1),
              note: tagNote(l10n, tag.after),
            ),
          );
        case (Change.erased, _, _):
          changed.add(
            ValuesRow(
              tag.before.first,
              tag.before.sublist(1),
              isStruck: true,
              note: l10n.erasedWhenSigned,
              isWarning: true,
            ),
          );
        default:
          changed.add(
            ValuesRow(
              tag.after.first,
              tag.after.sublist(1),
              replaced: tag.change == Change.changed
                  ? tag.before.sublist(1)
                  : const [],
              isStruck: isRemovedAtSigning,
              note: isRemovedAtSigning
                  ? l10n.clientTagRemoved
                  : tagNote(l10n, tag.after),
            ),
          );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (added.isNotEmpty || removed.isNotEmpty)
          PeopleChangesView(
            added: added,
            removed: removed,
            isFollowList: isFollowList,
          ),
        if (changed.isNotEmpty)
          ValuesTable(rows: changed, valueStyle: monospace)
        else if (added.isEmpty && removed.isEmpty)
          const _NoChanges(),
        if (unchanged.isNotEmpty)
          UnchangedRows(
            label: l10n.unchangedTags(unchanged.length),
            rows: unchanged,
            valueStyle: monospace,
          ),
      ],
    );
  }

  static String? _personOf(List<String> tag) => switch (tag) {
    ['p', final pubkey, ...] when isHexKey(pubkey) => pubkey,
    _ => null,
  };
}

class _NoChanges extends StatelessWidget {
  const _NoChanges();

  @override
  Widget build(BuildContext context) {
    return Text(
      AppLocalizations.of(context)!.noChanges,
      style: Theme.of(context).textTheme.bodyLarge,
    );
  }
}

/// Rows that signing keeps as they are, folded away behind a button that
/// says how many.
class UnchangedRows extends StatefulWidget {
  final String label;
  final List<ValuesRow> rows;
  final TextStyle? valueStyle;

  const UnchangedRows({
    super.key,
    required this.label,
    required this.rows,
    this.valueStyle,
  });

  @override
  State<UnchangedRows> createState() => _UnchangedRowsState();
}

class _UnchangedRowsState extends State<UnchangedRows> {
  bool _isShown = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Semantics(
            expanded: _isShown,
            child: TextButton.icon(
              onPressed: () => setState(() => _isShown = !_isShown),
              icon: Icon(_isShown ? Icons.expand_less : Icons.expand_more),
              label: Text(widget.label),
            ),
          ),
        ),
        if (_isShown)
          ValuesTable(rows: widget.rows, valueStyle: widget.valueStyle),
      ],
    );
  }
}

Color _personChangeColor(BuildContext context, {required bool isAdded}) {
  final theme = Theme.of(context);
  if (!isAdded) return theme.colorScheme.error;
  return theme.brightness == Brightness.light
      ? Colors.green.shade800
      : Colors.green.shade300;
}

/// The people the `p` tags of an event add and remove, such as follows.
class PeopleChangesView extends StatelessWidget {
  final List<String> added;
  final List<String> removed;

  /// The people are follows.
  final bool isFollowList;

  const PeopleChangesView({
    super.key,
    required this.added,
    required this.removed,
    required this.isFollowList,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (added.isNotEmpty)
          _PeopleGroup(
            title: isFollowList
                ? l10n.addingFollowsCount(added.length)
                : l10n.addingPeopleCount(added.length),
            pubkeys: added,
            isAdded: true,
          ),
        if (removed.isNotEmpty)
          _PeopleGroup(
            title: isFollowList
                ? l10n.removingFollowsCount(removed.length)
                : l10n.removingPeopleCount(removed.length),
            pubkeys: removed,
            isAdded: false,
          ),
      ],
    );
  }
}

class _PeopleGroup extends StatelessWidget {
  final String title;
  final List<String> pubkeys;
  final bool isAdded;

  const _PeopleGroup({
    required this.title,
    required this.pubkeys,
    required this.isAdded,
  });

  @override
  Widget build(BuildContext context) {
    final color = _personChangeColor(context, isAdded: isAdded);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Row(
          spacing: 8,
          children: [
            Icon(
              isAdded ? Icons.person_add : Icons.person_remove,
              color: color,
              size: 20,
            ),
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(color: color, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        for (final pubkey in pubkeys) _PersonCard(pubkey: pubkey, color: color),
      ],
    );
  }
}

class _PersonCard extends StatelessWidget {
  final String pubkey;
  final Color color;

  const _PersonCard({required this.pubkey, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: color.withValues(alpha: 0.3)),
        borderRadius: BorderRadius.circular(12),
        color: color.withValues(alpha: 0.05),
      ),
      child: ListTile(
        leading: ProfilePicture(pubkey: pubkey, radius: 20),
        title: ProfileName(
          pubkey: pubkey,
          style: Theme.of(context).textTheme.bodyLarge
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(Npub(pubkey).encode(), overflow: TextOverflow.ellipsis),
      ),
    );
  }
}
