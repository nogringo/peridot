import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/screens/request/widgets/profile_changes.dart';

void main() {
  test('the fields of the new profile come first, then those it drops', () {
    final fields = profileChanges(
      {'name': 'Alice', 'nip05': 'alice@example.com', 'about': ''},
      {'about': 'Hello', 'name': 'Alicia', 'bot': false, 'website': null},
    );

    expect(
      [for (final field in fields) (field.key, field.change)],
      [
        ('about', FieldChange.added),
        ('name', FieldChange.changed),
        ('bot', FieldChange.added),
        ('website', FieldChange.unchanged),
        ('nip05', FieldChange.erased),
      ],
    );
    expect(fields[2].after, 'false');
    expect(fields[4].after, '');
  });

  test('a field left empty erases the value it had', () {
    final [field] = profileChanges(
      {'picture': 'https://example.com/p.png'},
      {'picture': ''},
    );

    expect(field.change, FieldChange.erased);
    expect(field.before, 'https://example.com/p.png');
  });
}
