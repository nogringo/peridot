import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_nip07/dostr_nip07.dart';
import 'package:dostr_nip55/dostr_nip55.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/config.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/models/signer_account.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/setting_keys.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../bunker/mocks/spy_signer.dart';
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

  group('signer accounts', () {
    SpySigner newSigner([String? privateKey]) {
      final signer = SpySigner(
        const Bip340SignerFactory().create(
          privateKey ?? Bip340.generateKeyPair().privateKey,
        ),
      );
      addTearDown(() => Repository.bunker.removeSigner(signer.publicKey));
      return signer;
    }

    Future<Object?> storedAccounts() async => jsonDecode(
      (await const FlutterSecureStorage().read(
        key: StorageKeys.signerAccounts,
      ))!,
    );

    test('addSignerAccount registers the signer and persists it', () async {
      final signer = newSigner();

      final added = await repository.addSignerAccount(
        Nip07Account(signer.publicKey),
        signer,
      );

      expect(added, isTrue);
      expect(repository.usersPubkeys, {signer.publicKey});
      expect(repository.signerAccounts.keys, [signer.publicKey]);
      expect(Repository.bunker.privateKeys, isEmpty);
      expect(await storedAccounts(), [
        {'type': 'nip07', 'pubkey': signer.publicKey},
      ]);
    });

    test('addSignerAccount leaves an account already added', () async {
      final keyPair = Bip340.generateKeyPair();
      await repository.addAccount(keyPair.privateKey);
      final signer = newSigner(keyPair.privateKey);

      final added = await repository.addSignerAccount(
        Nip07Account(signer.publicKey),
        signer,
      );

      expect(added, isFalse);
      expect(repository.signerAccounts, isEmpty);
      expect(Repository.bunker.privateKeys, [keyPair.privateKey]);
      expect(signer.isDisposed, isFalse);
    });

    test('a new repository restores the signer of each account', () async {
      final extension = newSigner();
      final signerApp = newSigner();
      await repository.addSignerAccount(
        Nip07Account(extension.publicKey),
        extension,
      );
      await repository.addSignerAccount(
        Nip55Account(signerApp.publicKey, package: 'com.example.signer'),
        signerApp,
      );
      Repository.bunker
        ..removeSigner(extension.publicKey)
        ..removeSigner(signerApp.publicKey);

      final restored = Repository();
      await restored.loadSignerAccounts();
      await restored.open(storage);

      expect(restored.usersPubkeys, {extension.publicKey, signerApp.publicKey});
      expect(restored.signerAccounts[extension.publicKey], isA<Nip07Account>());
      expect(
        Repository.bunker.removeSigner(extension.publicKey),
        isA<Nip07Signer>(),
      );
      final restoredApp = Repository.bunker.removeSigner(signerApp.publicKey);
      expect(
        (restoredApp! as Nip55Signer).signerApp.package,
        'com.example.signer',
      );
    });

    test('removeAccount closes the signer and forgets the account', () async {
      final signer = newSigner();
      await repository.addSignerAccount(Nip07Account(signer.publicKey), signer);

      await repository.removeAccount(signer.publicKey);

      expect(repository.usersPubkeys, isEmpty);
      expect(repository.signerAccounts, isEmpty);
      expect(signer.isDisposed, isTrue);
      expect(Repository.bunker.removeSigner(signer.publicKey), isNull);
      expect(await storedAccounts(), isEmpty);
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
      repository.appLastUsed = {App.idOf('app1', 'bunker1'): 1700000000000};
      await repository.saveBunkerState();
      await repository.saveAppLastUsed();

      Repository.bunker.removePrivateKey(keyPair.publicKey);
      setBunkerApps([]);
      Repository.bunker.defaultBunkerRelays.clear();

      final restored = Repository();
      await restored.loadPrivateKeys();
      await restored.open(storage);

      expect(restored.usersPubkeys, {keyPair.publicKey});
      expect(restored.appLastUsed, {
        App.idOf('app1', 'bunker1'): 1700000000000,
      });
      expect(Repository.bunker.privateKeys, [keyPair.privateKey]);
      expect(Repository.bunker.defaultBunkerRelays, [
        'wss://relay.example.com',
      ]);
      expect(Repository.bunker.apps, hasLength(1));
      final restoredApp = Repository.bunker.apps.single;
      expect(restoredApp.appPubkey, 'app1');
      expect(restoredApp.bunkerPubkey, 'bunker1');
      expect(restoredApp.name, 'Coracle');
      expect(restoredApp.rules, [Rule(method: 'ping')]);
    });

    test('the last use saved by app pubkey goes to each app of it', () async {
      final first = app(appPubkey: 'app1', bunkerPubkey: 'bunker1');
      final second = app(appPubkey: 'app1', bunkerPubkey: 'bunker2');
      await storage.writeSettings({
        SettingKeys.apps: [first.toJson(), second.toJson()],
        SettingKeys.appLastUsed: {'app1': 1700000000000, 'gone': 1},
      });
      setBunkerApps([]);

      final restored = Repository();
      await restored.open(storage);

      expect(restored.appLastUsed, {
        first.id: 1700000000000,
        second.id: 1700000000000,
      });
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
      await putRequest(
        bunkerRequest(id: 'sameKey', appPubkey: 'app1', bunkerPubkey: 'other'),
      );
    });

    test('removeApp deletes the app and only its requests', () async {
      // the bunker key of the requests of bunkerRequest
      final removed = app(appPubkey: 'app1', bunkerPubkey: 'bunker');
      final kept = app(appPubkey: 'app2', bunkerPubkey: 'bunker');
      final sameKey = app(appPubkey: 'app1', bunkerPubkey: 'other');
      setBunkerApps([removed, kept, sameKey]);
      await repository.saveApps();

      await repository.removeApp(removed);

      expect(Repository.bunker.apps, [kept, sameKey]);
      final savedApps =
          (await storage.readSettings())[SettingKeys.apps] as List;
      expect(savedApps.map((app) => app['bunkerPubkey']), ['bunker', 'other']);
      final remaining = await repository.requestLog.find(const RequestQuery());
      expect(
        remaining.map((r) => r.originalRequest.id),
        unorderedEquals(['pending2', 'sameKey']),
      );
    });
  });

  group('rules', () {
    test('a new rule answers the pending requests it matches', () async {
      setBunkerApps([
        // the bunker key of the requests of bunkerRequest
        app(appPubkey: 'app1', bunkerPubkey: 'bunker'),
        app(appPubkey: 'app2', bunkerPubkey: 'bunker'),
      ]);
      final app1 = Repository.bunker.apps.first;
      Repository.bunker.enableApp(app1);
      Repository.bunker.enableApp(Repository.bunker.apps.last);

      String event(int kind) => jsonEncode({'kind': kind, 'content': ''});
      for (final (id, appPubkey, kind) in [
        ('note', 'app1', 1),
        ('reaction', 'app1', 7),
        ('otherApp', 'app2', 1),
      ]) {
        await repository.requestLog.put(
          bunkerRequest(
            id: id,
            appPubkey: appPubkey,
            command: Nip46Commands.signEvent,
            params: [event(kind)],
          ),
        );
      }
      final rejected = <String>[];
      final sub = Repository.bunker.blockedRequestsStream.listen(
        (answered) => rejected.add(answered.request.id),
      );
      addTearDown(sub.cancel);

      final rule = Rule(
        method: 'sign_event',
        kind: 1,
        action: RuleAction.reject,
      );
      Repository.bunker.setRule(app: app1, rule: rule);
      await repository.answerPendingRequests(app1, rule);

      expect(rejected, ['note']);
    });
  });
}
