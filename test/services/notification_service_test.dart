import 'dart:io';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/services/notification_service.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../bunker/mocks/mock_relay.dart';
import '../helpers/fixtures.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  late bool isGranted;
  late int requests;
  late List<String> shown;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    isGranted = false;
    requests = 0;
    shown = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'areNotificationsEnabled':
          return isGranted;
        case 'requestNotificationsPermission':
          requests++;
          return isGranted = true;
        case 'show':
          shown.add((call.arguments as Map)['body'] as String);
          return null;
        default:
          return true;
      }
    });
  });

  test('is off until Android grants the permission', () async {
    final service = await NotificationService().init();
    expect(service.isNotificationEnabled.value, isFalse);

    await service.requestAndroidPermission();

    expect(requests, 1);
    expect(service.isNotificationEnabled.value, isTrue);
  });

  test('does not ask for a permission that Android granted', () async {
    isGranted = true;
    final service = await NotificationService().init();

    await service.requestAndroidPermission();

    expect(requests, 0);
    expect(service.isNotificationEnabled.value, isTrue);
  });

  test('does not ask once the user turned the notifications off', () async {
    FlutterSecureStorage.setMockInitialValues({
      'notifications_enabled': 'false',
    });
    final service = await NotificationService().init();

    await service.requestAndroidPermission();

    expect(requests, 0);
    expect(service.isNotificationEnabled.value, isFalse);
  });

  group('a request that waits for the user', () {
    late Repository repository;
    late KeyPair user;

    setUp(() async {
      isGranted = true;
      final service = await NotificationService().init();
      user = Bip340.generateKeyPair();
      repository = testRepository();
      await repository.open(SqliteAppStorage.inMemory());
      repository
        ..listenToBunker()
        ..bunker.addPrivateKey(user.privateKey);
      service.notifyRequests(repository);
      addTearDown(repository.bunker.dispose);
    });

    test('is shown without any interface', () async {
      // the test binding answers every HttpClient itself
      HttpOverrides.global = null;
      final relay = MockRelay();
      await relay.startServer();
      addTearDown(relay.stopServer);
      final bunkerKey = Bip340.generateKeyPair();
      final client = const Bip340SignerFactory().createWithNewKeyPair();
      repository.bunker
        ..addPrivateKey(bunkerKey.privateKey)
        ..addApp(
          nip46App(
            appPubkey: client.publicKey,
            bunkerPubkey: bunkerKey.publicKey,
            userPubkey: user.publicKey,
            relays: [relay.url],
            name: 'Example',
            isEnabled: true,
          ),
        )
        ..start();
      final relayManager = RelayManager(
        nostrTransportFactory: webSocketTransportFactory(),
      );
      addTearDown(relayManager.dispose);
      final content = await client.encryptNip44(
        plaintext: '{"id":"1","method":"get_public_key","params":[]}',
        recipientPubkey: bunkerKey.publicKey,
      );
      final pending = repository.newPendingRequests.first;
      RelayPublishes(relayManager: relayManager).publish(
        await client.sign(
          Nip01Event(
            pubkey: client.publicKey,
            kind: 24133,
            tags: [
              ['p', bunkerKey.publicKey],
            ],
            content: content,
          ),
        ),
        relays: [RelayUrl.parse(relay.url)],
      );
      await pending;
      await pumpEventQueue();

      expect(shown, [AppLocalizationsEn().newPendingRequestBody('Example')]);
    });

    test('is not shown when its Android app opened Peridot', () async {
      const connection = Nip55Connection(
        package: 'com.example.app',
        certificate: 'c0ffee',
      );
      repository.bunker.connectAndroidApp(
        connection: connection,
        userPubkey: user.publicKey,
      );

      final pending = repository.newPendingRequests.first;
      repository.bunker.nip55.open(
        Nip55Call(
          connection: connection,
          type: 'sign_event',
          payload: '{"kind":1,"content":"","tags":[],"created_at":1700000000}',
          currentUser: user.publicKey,
        ),
      );
      await pending;
      await pumpEventQueue();

      expect(shown, isEmpty);
    });
  });
}
