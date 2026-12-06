import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/utils/copy_secret.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late List<MethodCall> calls;

  setUp(() {
    calls = [];
    for (final channel in const [
      MethodChannel('peridot/nip55'),
      SystemChannels.platform,
    ]) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
    }
  });

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('copies a secret as one on Android', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;

    await copySecret('nsec1');

    expect(calls.single, isMethodCall('copySecret', arguments: 'nsec1'));
  });

  test('copies a secret as a text elsewhere', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;

    await copySecret('nsec1');

    expect(calls.single.method, 'Clipboard.setData');
  });
}
