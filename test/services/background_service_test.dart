import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/services/background_service.dart';

import '../helpers/fixtures.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final remoteApp = app(
    appPubkey: Bip340.generateKeyPair().publicKey,
    bunkerPubkey: Bip340.generateKeyPair().publicKey,
    userPubkey: Bip340.generateKeyPair().publicKey,
  ).copyWith(isEnabled: true);
  late Repository repository;
  late List<Object?> calls;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    calls = [];
    messenger.setMockMethodCallHandler(const MethodChannel('peridot/nip55'), (
      call,
    ) async {
      if (call.method == 'runInBackground') calls.add(call.arguments);
      return null;
    });
    repository = testRepository();
  });

  tearDown(() => repository.bunker.dispose());

  test('runs while an app over relays is enabled', () async {
    await BackgroundService(repository).init();
    expect(calls, [false]);

    final bunker = repository.bunker..addApp(remoteApp);
    await pumpEventQueue();
    expect(calls, [false, true]);

    bunker.disableApp(remoteApp);
    await pumpEventQueue();
    expect(calls, [false, true, false]);

    bunker.enableApp(remoteApp);
    await pumpEventQueue();
    bunker.removeApp(remoteApp);
    await pumpEventQueue();
    expect(calls, [false, true, false, true, false]);
  });

  test('does not run for the apps of the device', () async {
    final user = Bip340.generateKeyPair();
    repository.bunker
      ..addPrivateKey(user.privateKey)
      ..connectAndroidApp(
        connection: const Nip55Connection(
          package: 'com.example.app',
          certificate: 'c0ffee',
        ),
        userPubkey: user.publicKey,
      );

    await BackgroundService(repository).init();
    expect(calls, [false]);
  });

  test('stays off once the user turned it off', () async {
    repository.bunker.addApp(remoteApp);
    final service = await BackgroundService(repository).init();
    await service.setEnabled(false);
    expect(calls, [true, false]);

    final restarted = await BackgroundService(repository).init();
    expect(restarted.isEnabled.value, isFalse);
    expect(calls, [true, false, false]);
  });
}
