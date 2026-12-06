import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/utils/event_changes.dart';

// Lists, which equals compares deeply, unlike records.
List<List<Object>> changesOf(List<TagChange> tags) => [
  for (final tag in tags) [tag.before, tag.after, tag.change],
];

void main() {
  test('the fields of the new profile come first, then those it drops', () {
    final fields = fieldChanges(
      {'name': 'Alice', 'nip05': 'alice@example.com', 'about': ''},
      {'about': 'Hello', 'name': 'Alicia', 'bot': false, 'website': null},
    );

    expect(
      [for (final field in fields) (field.key, field.change)],
      [
        ('about', Change.added),
        ('name', Change.changed),
        ('bot', Change.added),
        ('website', Change.unchanged),
        ('nip05', Change.erased),
      ],
    );
    expect(fields[2].after, 'false');
    expect(fields[4].after, '');
  });

  test('a field left empty erases the value it had', () {
    final [field] = fieldChanges(
      {'picture': 'https://example.com/p.png'},
      {'picture': ''},
    );

    expect(field.change, Change.erased);
    expect(field.before, 'https://example.com/p.png');
  });

  test('the tags of the event come first, then those it erases', () {
    final changes = tagChanges(
      [
        ['t', 'nostr'],
        ['t', 'bitcoin'],
        ['t', 'nostr'],
      ],
      [
        ['t', 'zaps'],
        ['t', 'nostr'],
      ],
    );

    expect(changesOf(changes), [
      [
        <String>[],
        ['t', 'zaps'],
        Change.added,
      ],
      [
        ['t', 'nostr'],
        ['t', 'nostr'],
        Change.unchanged,
      ],
      [
        ['t', 'bitcoin'],
        <String>[],
        Change.erased,
      ],
      [
        ['t', 'nostr'],
        <String>[],
        Change.erased,
      ],
    ]);
  });

  test('a tag with the name and the first value of another one changes it', () {
    final changes = tagChanges(
      [
        ['r', 'wss://a.example.com', 'read'],
        ['r', 'wss://b.example.com'],
      ],
      [
        ['r', 'wss://b.example.com'],
        ['r', 'wss://a.example.com'],
      ],
    );

    expect(changesOf(changes), [
      [
        ['r', 'wss://b.example.com'],
        ['r', 'wss://b.example.com'],
        Change.unchanged,
      ],
      [
        ['r', 'wss://a.example.com', 'read'],
        ['r', 'wss://a.example.com'],
        Change.changed,
      ],
    ]);
  });

  test('the only tag of a name changes the only one before, unless a single '
      'letter names it', () {
    final changes = tagChanges(
      [
        ['title', 'Draft'],
        ['p', 'bob'],
      ],
      [
        ['title', 'Final'],
        ['p', 'carol'],
      ],
    );

    expect(changesOf(changes), [
      [
        ['title', 'Draft'],
        ['title', 'Final'],
        Change.changed,
      ],
      [
        <String>[],
        ['p', 'carol'],
        Change.added,
      ],
      [
        ['p', 'bob'],
        <String>[],
        Change.erased,
      ],
    ]);
  });

  test('a name used twice pairs no tag by name alone', () {
    final changes = tagChanges(
      [
        ['image', 'a.png'],
        ['image', 'b.png'],
      ],
      [
        ['image', 'c.png'],
      ],
    );

    expect(
      [for (final tag in changes) tag.change],
      [Change.added, Change.erased, Change.erased],
    );
  });

  test('a text changes, empty standing for none', () {
    expect(textChange('', ''), Change.unchanged);
    expect(textChange('', 'hello'), Change.added);
    expect(textChange('hello', 'hi'), Change.changed);
    expect(textChange('hello', ''), Change.erased);
  });
}
