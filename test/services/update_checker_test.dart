import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/services/update_checker.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late DateTime now;
  late List<Uri> asked;
  late Future<Uint8List?> Function() answer;

  Uint8List json(Object? value) => utf8.encode(jsonEncode(value));

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    now = DateTime(2026, 12, 22);
    asked = [];
    answer = () async => json({'tag_name': 'v1.11.0'});
  });

  Future<UpdateChecker> start({String? currentVersion = '1.10.0'}) async {
    final checker = await UpdateChecker(
      currentVersion: currentVersion,
      fetch: (uri, {required maxBytes}) {
        asked.add(uri);
        return answer();
      },
      now: () => now,
    ).init();
    addTearDown(checker.dispose);
    await pumpEventQueue();
    return checker;
  }

  Future<void> comeBack() async {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpEventQueue();
  }

  test('finds the latest release on GitHub', () async {
    final checker = await start();

    expect(asked.single.host, 'api.github.com');
    expect(checker.newVersion.value, '1.11.0');
  });

  for (final (current, latest, expected) in [
    ('1.10.0', 'v1.10.1', '1.10.1'),
    ('1.9.0', 'v1.10.0', '1.10.0'),
    ('1.10.0', 'v2.0.0', '2.0.0'),
    ('1.10.0', 'v1.10.0', null),
    ('1.10.0', 'v1.9.9', null),
    ('2.0.0', 'v1.10.0', null),
    ('1.10.0', 'nightly', null),
    (null, 'v1.11.0', null),
  ]) {
    test('$latest over $current gives $expected', () async {
      answer = () async => json({'tag_name': latest});
      final checker = await start(currentVersion: current);
      expect(checker.newVersion.value, expected);
    });
  }

  test('reads the version.json of the web app', () async {
    answer = () async => json({'app_name': 'peridot', 'version': '1.11.0'});
    expect((await start()).newVersion.value, '1.11.0');
  });

  for (final (name, failure) in <(String, Future<Uint8List?> Function())>[
    ('no network', () async => throw Exception('offline')),
    ('a refusal', () async => null),
    ('no JSON', () async => utf8.encode('<html>')),
    ('another JSON', () async => json(['v1.11.0'])),
  ]) {
    test('$name shows nothing, and is tried again after an hour', () async {
      answer = failure;
      final checker = await start();
      expect(checker.newVersion.value, isNull);

      answer = () async => json({'tag_name': 'v1.11.0'});
      now = now.add(const Duration(minutes: 59));
      await comeBack();
      expect(asked, hasLength(1));

      now = now.add(const Duration(minutes: 1));
      await comeBack();
      expect(checker.newVersion.value, '1.11.0');
    });
  }

  test('asks again when the user comes back a day later', () async {
    answer = () async => json({'tag_name': 'v1.10.0'});
    final checker = await start();

    answer = () async => json({'tag_name': 'v1.11.0'});
    now = now.add(const Duration(hours: 23));
    await comeBack();
    expect(asked, hasLength(1));

    now = now.add(const Duration(hours: 1));
    await comeBack();
    expect(asked, hasLength(2));
    expect(checker.newVersion.value, '1.11.0');
  });

  test('asks nothing once turned off, even after a restart', () async {
    final checker = await start();
    await checker.setEnabled(false);
    expect(checker.newVersion.value, isNull);

    final restarted = await start();
    now = now.add(const Duration(days: 2));
    await comeBack();
    expect(restarted.isEnabled.value, isFalse);
    expect(asked, hasLength(1));

    await restarted.setEnabled(true);
    await pumpEventQueue();
    expect(restarted.newVersion.value, '1.11.0');
  });

  test('ignores an answer that comes once turned off', () async {
    final late = Completer<Uint8List?>();
    answer = () => late.future;
    final checker = await start();

    await checker.setEnabled(false);
    late.complete(json({'tag_name': 'v1.11.0'}));
    await pumpEventQueue();
    expect(checker.newVersion.value, isNull);
  });
}
