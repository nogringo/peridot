import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:peridot/config.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/setting_keys.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../helpers/fixtures.dart';

void main() {
  late RelayManager relayManager;
  late Repository repository;
  late AppStorage storage;

  setUpAll(() => relayManager = setUpRepositoryDependencies());

  tearDownAll(() => relayManager.dispose());

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    final bunker = Repository.bunker;
    for (final privateKey in bunker.privateKeys) {
      bunker.removePrivateKey(Bip340.getPublicKey(privateKey));
    }
    setBunkerApps([]);
    bunker.defaultBunkerRelays.clear();

    storage = SqliteAppStorage.inMemory();
    repository = Repository();
    await repository.open(storage);
  });

  group('accounts', () {
    test('addAccount registers the key and persists it', () async {
      final keyPair = Bip340.generateKeyPair();

      await repository.addAccount(keyPair.privateKey);

      expect(repository.usersPubkeys, {keyPair.publicKey});
      expect(Repository.bunker.privateKeys, [keyPair.privateKey]);

      final stored = await const FlutterSecureStorage().read(
        key: StorageKeys.privateKeys,
      );
      expect(jsonDecode(stored!), [keyPair.privateKey]);
    });

    test('removeAccount forgets the key and persists it', () async {
      final kept = Bip340.generateKeyPair();
      final removed = Bip340.generateKeyPair();
      await repository.addAccount(kept.privateKey);
      await repository.addAccount(removed.privateKey);

      await repository.removeAccount(removed.publicKey);

      expect(repository.usersPubkeys, {kept.publicKey});
      expect(Repository.bunker.privateKeys, [kept.privateKey]);

      final stored = await const FlutterSecureStorage().read(
        key: StorageKeys.privateKeys,
      );
      expect(jsonDecode(stored!), [kept.privateKey]);
    });
  });

  group('bunker state', () {
    test('a new repository restores what the previous one saved', () async {
      final keyPair = Bip340.generateKeyPair();
      await repository.addAccount(keyPair.privateKey);
      setBunkerApps([
        app(appPubkey: 'app1', bunkerPubkey: 'bunker1', name: 'Coracle'),
      ]);
      Repository.bunker.defaultBunkerRelays.add('wss://relay.example.com');
      repository.appLastUsed = {'app1': 1700000000000};
      await repository.saveBunkerState();
      await repository.saveAppLastUsed();

      Repository.bunker.removePrivateKey(keyPair.publicKey);
      setBunkerApps([]);
      Repository.bunker.defaultBunkerRelays.clear();

      final restored = Repository();
      await restored.loadPrivateKeys();
      await restored.open(storage);

      expect(restored.usersPubkeys, {keyPair.publicKey});
      expect(restored.appLastUsed, {'app1': 1700000000000});
      expect(Repository.bunker.privateKeys, [keyPair.privateKey]);
      expect(Repository.bunker.defaultBunkerRelays, [
        'wss://relay.example.com',
      ]);
      expect(Repository.bunker.apps, hasLength(1));
      final restoredApp = Repository.bunker.apps.single;
      expect(restoredApp.appPubkey, 'app1');
      expect(restoredApp.bunkerPubkey, 'bunker1');
      expect(restoredApp.name, 'Coracle');
      expect(restoredApp.permissions.single.command, 'ping');
    });

    test('loading with nothing saved leaves the bunker empty', () async {
      await repository.loadPrivateKeys();
      await repository.open(SqliteAppStorage.inMemory());

      expect(repository.usersPubkeys, isEmpty);
      expect(Repository.bunker.privateKeys, isEmpty);
      expect(Repository.bunker.apps, isEmpty);
    });
  });

  group('requests', () {
    Future<void> putRequest(BunkerRequest request) =>
        repository.requestLog.put(request);

    setUp(() async {
      await putRequest(bunkerRequest(id: 'pending1', appPubkey: 'app1'));
      await putRequest(
        bunkerRequest(
          id: 'blocked1',
          appPubkey: 'app1',
          status: BunkerRequestStatus.blocked,
        ),
      );
      await putRequest(
        bunkerRequest(
          id: 'processed1',
          appPubkey: 'app1',
          status: BunkerRequestStatus.processed,
        ),
      );
      await putRequest(bunkerRequest(id: 'pending2', appPubkey: 'app2'));
    });

    test('removeApp deletes the app and only its requests', () async {
      final removed = app(appPubkey: 'app1', bunkerPubkey: 'bunker1');
      final kept = app(appPubkey: 'app2', bunkerPubkey: 'bunker2');
      setBunkerApps([removed, kept]);
      await repository.saveApps();

      await repository.removeApp(removed);

      expect(Repository.bunker.apps, [kept]);
      final savedApps =
          (await storage.readSettings())[SettingKeys.apps] as List;
      expect(savedApps.map((app) => app['appPubkey']), ['app2']);
      final remaining = await repository.requestLog.find(const RequestQuery());
      expect(remaining.map((r) => r.originalRequest.id), ['pending2']);
    });
  });
}
