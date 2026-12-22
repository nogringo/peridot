import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/storage/secure_storage.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('writes one value at a time, in order, even after a failure', () async {
    final log = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      final value = call.arguments['value'] as String;
      log.add('start $value');
      await Future<void>.delayed(const Duration(milliseconds: 1));
      log.add('end $value');
      if (value == '1') throw PlatformException(code: 'failed');
      return null;
    });

    final first = secureStorage.write(key: 'a', value: '1');
    final second = secureStorage.write(key: 'b', value: '2');
    final third = secureStorage.write(key: 'a', value: '3');

    await expectLater(first, throwsA(isA<PlatformException>()));
    await Future.wait([second, third]);
    expect(log, ['start 1', 'end 1', 'start 2', 'end 2', 'start 3', 'end 3']);
  });
}
