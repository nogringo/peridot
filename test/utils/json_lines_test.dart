import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/utils/json_lines.dart';

void main() {
  test('An event keeps each tag on a single line', () {
    final event = {
      'kind': 30078,
      'content': 'Records read time',
      'tags': [
        ['d', 'seen_notifications_at'],
        ['p', 'abc', 'wss://relay.example'],
      ],
      'created_at': 1796475746,
    };

    expect(jsonLines(event).join('\n'), '''
{
  "kind": 30078,
  "content": "Records read time",
  "tags": [
    ["d", "seen_notifications_at"],
    ["p", "abc", "wss://relay.example"]
  ],
  "created_at": 1796475746
}''');
  });

  test('The key of a line is its prefix, so that its value wraps after it', () {
    final lines = jsonLines({'content': 'a long note'});

    expect(lines[1].prefix, '  "content": ');
    expect(lines[1].body, '"a long note"');
  });

  test('The lines decode to the value', () {
    final value = {
      'empty': <Object>[],
      'object': <String, Object>{},
      'nested': [
        {'a': 1},
        [true, null],
      ],
      'text': 'quote " and line\nbreak',
    };

    expect(jsonDecode(jsonLines(value).join('\n')), value);
  });
}
