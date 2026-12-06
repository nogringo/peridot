import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;

enum Change { unchanged, added, changed, erased }

/// A field of the JSON content of an event, such as a profile field, in the
/// version it replaces, [before], and in the event, [after].
typedef FieldChange = ({
  String key,
  String before,
  String after,
  Change change,
});

/// A tag of the version an event replaces, [before], and the tag of the event
/// that takes its place, [after]. One of them is empty for a tag added or
/// erased.
typedef TagChange = ({List<String> before, List<String> after, Change change});

/// A JSON value as text, empty for null.
String fieldText(Object? value) => switch (value) {
  null => '',
  final String text => text,
  _ => jsonEncode(value),
};

/// The JSON object [text] holds, or null.
Map? decodeJsonObject(String text) {
  try {
    return switch (jsonDecode(text)) {
      final Map object => object,
      _ => null,
    };
  } on FormatException {
    return null;
  }
}

/// The tags [text] holds as a JSON array, such as the private items of a
/// NIP-51 list, or null.
List<List<String>>? decodeJsonTags(String text) {
  try {
    return switch (jsonDecode(text)) {
      final List items when items.every(_isTag) => [
        for (final tag in items) List<String>.from(tag as List),
      ],
      _ => null,
    };
  } on FormatException {
    return null;
  }
}

bool _isTag(Object? item) =>
    item is List && item.isNotEmpty && item.every((value) => value is String);

/// How [after] changes [before], an empty text standing for none.
Change textChange(String before, String after) => switch ((before, after)) {
  _ when before == after => Change.unchanged,
  ('', _) => Change.added,
  (_, '') => Change.erased,
  _ => Change.changed,
};

/// The fields of [after], the JSON content of an event, next to those of
/// [before], the content it replaces: the fields of [after] in their order,
/// then those only [before] has, which signing erases.
List<FieldChange> fieldChanges(Map before, Map after) => [
  for (final key in {...after.keys, ...before.keys})
    _field('$key', fieldText(before[key]), fieldText(after[key])),
];

FieldChange _field(String key, String before, String after) =>
    (key: key, before: before, after: after, change: textChange(before, after));

/// The tags of [after], an event, next to those of [before], the version it
/// replaces: the tags of [after] in their order, then those only [before]
/// has, which signing erases.
///
/// A tag takes the place of the same tag, else of one with its name and first
/// value, such as a relay whose marker changes, else of the only tag of its
/// name, such as a title.
List<TagChange> tagChanges(
  List<List<String>> before,
  List<List<String>> after,
) {
  before = [
    for (final tag in before)
      if (tag.isNotEmpty) tag,
  ];
  after = [
    for (final tag in after)
      if (tag.isNotEmpty) tag,
  ];
  final matches = List<int?>.filled(after.length, null);
  final isTaken = List.filled(before.length, false);

  void match(Object? Function(List<String> tag) keyOf) {
    final candidates = <Object, List<int>>{};
    for (final (i, tag) in before.indexed) {
      if (isTaken[i]) continue;
      if (keyOf(tag) case final key?) (candidates[key] ??= []).add(i);
    }
    for (final (i, tag) in after.indexed) {
      if (matches[i] != null) continue;
      final indices = switch (keyOf(tag)) {
        final key? => candidates[key],
        null => null,
      };
      if (indices == null || indices.isEmpty) continue;
      final j = indices.removeAt(0);
      matches[i] = j;
      isTaken[j] = true;
    }
  }

  final namesBefore = _countNames(before);
  final namesAfter = _countNames(after);
  match(jsonEncode);
  match((tag) => tag.length > 1 ? (tag[0], tag[1]) : null);
  // A single-letter tag is an item of a list, such as a `p` or a `t`, which
  // another one does not replace.
  match(
    (tag) =>
        tag[0].length > 1 && namesBefore[tag[0]] == 1 && namesAfter[tag[0]] == 1
        ? tag[0]
        : null,
  );

  return [
    for (final (i, tag) in after.indexed)
      switch (matches[i]) {
        null => (before: const [], after: tag, change: Change.added),
        final j when listEquals(before[j], tag) => (
          before: before[j],
          after: tag,
          change: Change.unchanged,
        ),
        final j => (before: before[j], after: tag, change: Change.changed),
      },
    for (final (j, tag) in before.indexed)
      if (!isTaken[j]) (before: tag, after: const [], change: Change.erased),
  ];
}

Map<String, int> _countNames(List<List<String>> tags) {
  final counts = <String, int>{};
  for (final tag in tags) {
    counts[tag[0]] = (counts[tag[0]] ?? 0) + 1;
  }
  return counts;
}
