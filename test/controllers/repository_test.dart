import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_nip07/dostr_nip07.dart';
import 'package:dostr_nip46/dostr_nip46.dart'
    show BunkerConnection, Nip46Signer;
import 'package:dostr_nip55/dostr_nip55.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/config.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/models/signer_account.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/secure_storage.dart';
import 'package:peridot/storage/setting_keys.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../bunker/mocks/mock_relay.dart';
import '../bunker/mocks/spy_signer.dart';
import '../helpers/fixtures.dart';

void main() {
  late RelayManager relayManager;
  late Repository repository;
  late AppStorage storage;

  setUpAll(
    () => relayManager = RelayManager(
      nostrTransportFactory: webSocketTransportFactory(),
    ),
  );

  tearDownAll(() => relayManager.dispose());

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    storage = SqliteAppStorage.inMemory();
    repository = testRepository(relayManager: relayManager);
    await repository.open(storage);
  });

  test('Android never erases the keys it fails to read', () {
    expect(secureStorage.aOptions.toMap()['resetOnError'], 'false');
  });

  test('a request that fails once allowed leaves the pending ones', () async {
    final keyPair = Bip340.generateKeyPair();
    repository.bunker.addPrivateKey(keyPair.privateKey);
    setBunkerApps(repository, [
      app(
        appPubkey: 'app1',
        bunkerPubkey: 'bunker',
        userPubkey: keyPair.publicKey,
      ),
    ]);
    repository.listenToBunker();
    final pending = bunkerRequest(
      id: 'req1',
      appPubkey: 'app1',
      command: Nip46Commands.nip44Decrypt,
      params: [keyPair.publicKey, 'not a text'],
    );
    await repository.requestLog.put(pending);

    await repository.bunker.processRequest(
      pending.originalRequest,
      decision: RequestDecision.user,
    );
    await pumpEventQueue();

    final failed = await repository.requestLog.get(pending.key);
    expect(failed!.status, BunkerRequestStatus.failed);
    expect(failed.decision, RequestDecision.user);
    expect(failed.error, startsWith('Error executing command'));
  });

  group('accounts', () {
    test('addAccount registers the key and persists it', () async {
      final keyPair = Bip340.generateKeyPair();

      await repository.addAccount(keyPair.privateKey);

      expect(repository.usersPubkeys, {keyPair.publicKey});
      expect(repository.bunker.privateKeys, [keyPair.privateKey]);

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
      expect(repository.bunker.privateKeys, [kept.privateKey]);

      final stored = await const FlutterSecureStorage().read(
        key: StorageKeys.privateKeys,
      );
      expect(jsonDecode(stored!), [kept.privateKey]);
    });
  });

  group('the name of an account', () {
    final account = Bip340.generateKeyPair();

    Future<Map<String, String>> savedNames() async {
      final restarted = testRepository(relayManager: relayManager);
      await restarted.open(storage);
      return restarted.accountNames;
    }

    setUp(() async {
      await repository.addAccount(account.privateKey);
      await repository.renameAccount(account.publicKey, 'Work');
    });

    test('is kept after a restart', () async {
      expect(repository.accountNames, {account.publicKey: 'Work'});
      expect(await savedNames(), {account.publicKey: 'Work'});
    });

    test('goes once emptied', () async {
      await repository.renameAccount(account.publicKey, '');

      expect(repository.accountNames, isEmpty);
      expect(await savedNames(), isEmpty);
    });

    test('goes with the account', () async {
      await repository.removeAccount(account.publicKey);

      expect(repository.accountNames, isEmpty);
      expect(await savedNames(), isEmpty);
    });
  });

  group('signer accounts', () {
    SpySigner newSigner([String? privateKey]) {
      final signer = SpySigner(
        const Bip340SignerFactory().create(
          privateKey ?? Bip340.generateKeyPair().privateKey,
        ),
      );
      addTearDown(() => repository.bunker.removeSigner(signer.publicKey));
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
      expect(repository.bunker.privateKeys, isEmpty);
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
      expect(repository.bunker.privateKeys, [keyPair.privateKey]);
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
      final restored = testRepository(relayManager: relayManager);
      await restored.loadSignerAccounts();
      await restored.open(storage);

      expect(restored.usersPubkeys, {extension.publicKey, signerApp.publicKey});
      expect(restored.signerAccounts[extension.publicKey], isA<Nip07Account>());
      expect(
        restored.bunker.removeSigner(extension.publicKey),
        isA<Nip07Signer>(),
      );
      final restoredApp = restored.bunker.removeSigner(signerApp.publicKey);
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
      expect(repository.bunker.removeSigner(signer.publicKey), isNull);
      expect(await storedAccounts(), isEmpty);
    });
  });

  group('the relays of a remote signer', () {
    late MockRelay oldRelay;
    late MockRelay newRelay;
    late Bunker remote;
    late App session;
    late BunkerConnection connection;

    setUp(() async {
      oldRelay = MockRelay();
      newRelay = MockRelay();
      for (final relay in [oldRelay, newRelay]) {
        await relay.startServer();
        addTearDown(relay.stopServer);
      }

      final user = Bip340.generateKeyPair();
      final remoteKey = Bip340.generateKeyPair();
      final client = Bip340.generateKeyPair();
      session = nip46App(
        appPubkey: client.publicKey,
        bunkerPubkey: remoteKey.publicKey,
        userPubkey: user.publicKey,
        relays: [oldRelay.url],
        rules: [Rule(method: 'ping')],
        isEnabled: true,
      );
      connection = BunkerConnection(
        privateKey: client.privateKey,
        remotePubkey: remoteKey.publicKey,
        relays: [RelayUrl.parse(oldRelay.url)],
      );

      final remoteRelayManager = RelayManager(
        nostrTransportFactory: webSocketTransportFactory(),
      );
      remote = Bunker(
        relayReqs: RelayReqs(
          relayManager: remoteRelayManager,
          eventVerifier: Bip340EventVerifier(),
        ),
        relayPublishes: RelayPublishes(relayManager: remoteRelayManager),
        signerFactory: const Bip340SignerFactory(),
        defaultBunkerRelays: const [],
        privateKeys: [user.privateKey, remoteKey.privateKey],
        apps: [session],
      );
      addTearDown(() async {
        await remote.dispose();
        await remoteRelayManager.dispose();
      });
      remote.start();
    });

    Future<void> waitUntil(FutureOr<bool> Function() condition) async {
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (!await condition()) {
        if (DateTime.now().isAfter(deadline)) fail('Waited too long');
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    Future<void> moveRemote() async {
      remote.updateApp(session.withNip46(relays: [newRelay.url]));
      await waitUntil(
        () => [oldRelay, newRelay].every(
          (relay) => relay.activeFilters.any(
            (filter) =>
                filter.pTags?.contains(connection.remotePubkey) ?? false,
          ),
        ),
      );
    }

    Nip46Signer restoreSigner(Repository repository) {
      final signer = repository.remoteSigners.restore(
        connection,
        session.userPubkey,
      );
      addTearDown(signer.dispose);
      return signer;
    }

    Future<List<RelayUrl>?> storedRelays() async {
      final stored = await const FlutterSecureStorage().read(
        key: StorageKeys.signerAccounts,
      );
      final accounts = jsonDecode(stored!) as List;
      if (accounts.isEmpty) return null;
      final account = SignerAccount.fromJson(accounts.single);
      return (account! as Nip46Account).connection.relays;
    }

    test('are asked for once it is added, and saved', () async {
      await moveRemote();
      final signer = restoreSigner(repository);

      await repository.addSignerAccount(
        Nip46Account(session.userPubkey, connection: connection),
        signer,
      );

      final moved = [RelayUrl.parse(newRelay.url)];
      await waitUntil(() async => (await storedRelays())?.first == moved.first);
      expect(await storedRelays(), moved);
      expect(signer.connection.relays, moved);
      await waitUntil(() => remote.apps.single.nip46.previousRelays.isEmpty);
    });

    test('are asked for again after a restart', () async {
      await repository.addSignerAccount(
        Nip46Account(session.userPubkey, connection: connection),
        restoreSigner(repository),
      );
      await repository.switchSignerRelays();
      expect(await storedRelays(), [RelayUrl.parse(oldRelay.url)]);

      await moveRemote();
      final restored = testRepository(relayManager: relayManager);
      await restored.loadSignerAccounts();
      await restored.open(storage);
      final signer =
          restored.bunker.signerOf(session.userPubkey)! as Nip46Signer;
      addTearDown(signer.dispose);
      await restored.switchSignerRelays();

      expect(await storedRelays(), [RelayUrl.parse(newRelay.url)]);
      await waitUntil(() => remote.apps.single.nip46.previousRelays.isEmpty);
      expect(await signer.ping(), 'pong');
    });

    test('do not bring back an account removed meanwhile', () async {
      await moveRemote();
      await repository.addSignerAccount(
        Nip46Account(session.userPubkey, connection: connection),
        restoreSigner(repository),
      );
      final switched = repository.switchSignerRelays();
      await repository.removeAccount(session.userPubkey);
      await switched;

      expect(repository.signerAccounts, isEmpty);
      expect(await storedRelays(), isNull);
    });
  });

  group('bunker state', () {
    test('a new repository restores what the previous one saved', () async {
      final keyPair = Bip340.generateKeyPair();
      await repository.addAccount(keyPair.privateKey);
      setBunkerApps(repository, [
        app(appPubkey: 'app1', bunkerPubkey: 'bunker1', name: 'Coracle'),
      ]);
      repository.bunker.defaultBunkerRelays.add('wss://relay.example.com');
      repository.appLastUsed = {
        Nip46Connection.idOf('app1', 'bunker1'): 1700000000000,
      };
      await repository.saveBunkerState();
      await repository.saveAppLastUsed();

      final restored = testRepository(relayManager: relayManager);
      await restored.loadPrivateKeys();
      await restored.open(storage);

      expect(restored.usersPubkeys, {keyPair.publicKey});
      expect(restored.appLastUsed, {
        Nip46Connection.idOf('app1', 'bunker1'): 1700000000000,
      });
      expect(restored.bunker.privateKeys, [keyPair.privateKey]);
      expect(restored.bunker.defaultBunkerRelays, ['wss://relay.example.com']);
      expect(restored.bunker.apps, hasLength(1));
      final restoredApp = restored.bunker.apps.single;
      expect(restoredApp.nip46.appPubkey, 'app1');
      expect(restoredApp.nip46.bunkerPubkey, 'bunker1');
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
      final restored = testRepository(relayManager: relayManager);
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
      expect(repository.bunker.privateKeys, isEmpty);
      expect(repository.bunker.apps, isEmpty);
    });
  });

  group('app pictures', () {
    final picture = Uint8List.fromList([1, 2, 3]);
    final withPicture = app(
      appPubkey: 'app1',
      bunkerPubkey: 'bunker1',
      image: 'https://app1.example.com/icon.png',
    );
    final withoutPicture = app(appPubkey: 'app2', bunkerPubkey: 'bunker2');

    late List<String> downloads;
    late Future<Uint8List?> Function(String url) download;

    Future<Repository> openRepository() async {
      final repository = testRepository(
        relayManager: relayManager,
        downloadAppImage: (url) {
          downloads.add(url);
          return download(url);
        },
      );
      await repository.open(storage);
      return repository;
    }

    setUp(() async {
      downloads = [];
      download = (_) async => picture;
      repository = await openRepository();
      setBunkerApps(repository, [withPicture, withoutPicture]);
    });

    test('an app gets its picture once, kept in the storage', () async {
      await repository.syncAppImages();
      await repository.syncAppImages();

      expect(downloads, ['https://app1.example.com/icon.png']);
      expect(repository.appImages, {withPicture.id: picture});
      expect(await storage.readAppImages(), {withPicture.id: picture});
    });

    test('a new repository shows the saved pictures', () async {
      await repository.saveApps();
      await repository.syncAppImages();
      downloads.clear();

      final restored = await openRepository();
      await restored.syncAppImages();

      expect(restored.appImages, {withPicture.id: picture});
      expect(downloads, isEmpty);
    });

    test('a picture that cannot be fetched is tried once a launch', () async {
      download = (_) async => null;
      await repository.syncAppImages();
      await repository.syncAppImages();
      expect(downloads, hasLength(1));
      expect(repository.appImages, isEmpty);

      final restored = await openRepository();
      setBunkerApps(restored, [withPicture]);
      await restored.syncAppImages();
      expect(downloads, hasLength(2));
    });

    test('the picture of a removed app is forgotten', () async {
      await repository.syncAppImages();

      await repository.removeApp(withPicture);
      await repository.syncAppImages();

      expect(repository.appImages, isEmpty);
      expect(await storage.readAppImages(), isEmpty);
    });

    test('an app removed while its picture downloads keeps none', () async {
      final pending = Completer<Uint8List?>();
      download = (_) => pending.future;
      final syncing = repository.syncAppImages();

      await repository.removeApp(withPicture);
      pending.complete(picture);
      await syncing;

      expect(repository.appImages, isEmpty);
      expect(await storage.readAppImages(), isEmpty);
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
      setBunkerApps(repository, [removed, kept, sameKey]);
      await repository.saveApps();

      await repository.removeApp(removed);

      expect(repository.bunker.apps, [kept, sameKey]);
      final savedApps =
          (await storage.readSettings())[SettingKeys.apps] as List;
      expect(savedApps.map((app) => app['bunkerPubkey']), ['bunker', 'other']);
      final remaining = await repository.requestLog.find(const RequestQuery());
      expect(
        remaining.map((r) => r.originalRequest.id),
        unorderedEquals(['pending2', 'sameKey']),
      );
    });

    test('removeAccount removes its apps and their requests', () async {
      final account = Bip340.generateKeyPair();
      await repository.addAccount(account.privateKey);
      final removed = app(
        appPubkey: 'app1',
        bunkerPubkey: 'bunker',
        userPubkey: account.publicKey,
      );
      final kept = app(appPubkey: 'app2', bunkerPubkey: 'bunker');
      setBunkerApps(repository, [removed, kept]);
      repository.appLastUsed = {removed.id: 1, kept.id: 2};

      await repository.removeAccount(account.publicKey);

      expect(repository.bunker.apps, [kept]);
      expect(repository.appLastUsed, {kept.id: 2});
      final settings = await storage.readSettings();
      expect(
        (settings[SettingKeys.apps] as List).map((app) => app['appPubkey']),
        ['app2'],
      );
      expect(settings[SettingKeys.appLastUsed], {kept.id: 2});
      final remaining = await repository.requestLog.find(const RequestQuery());
      expect(
        remaining.map((r) => r.originalRequest.id),
        unorderedEquals(['pending2', 'sameKey']),
      );
    });
  });

  group('rules', () {
    test('a new rule answers the pending requests it matches', () async {
      setBunkerApps(repository, [
        // the bunker key of the requests of bunkerRequest
        app(appPubkey: 'app1', bunkerPubkey: 'bunker'),
        app(appPubkey: 'app2', bunkerPubkey: 'bunker'),
      ]);
      final app1 = repository.bunker.apps.first;
      repository.bunker.enableApp(app1);
      repository.bunker.enableApp(repository.bunker.apps.last);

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
      final sub = repository.bunker.blockedRequestsStream.listen(
        (answered) => rejected.add(answered.request.id),
      );
      addTearDown(sub.cancel);

      final rule = Rule(
        method: 'sign_event',
        kind: 1,
        action: RuleAction.reject,
      );
      repository.bunker.setRule(app: app1, rule: rule);
      await repository.answerPendingRequests(app1, rule);

      expect(rejected, ['note']);
    });

    group('the count of the pending requests that a rule would answer', () {
      late App app1;

      setUp(() async {
        setBunkerApps(repository, [
          app(appPubkey: 'app1', bunkerPubkey: 'bunker'),
          app(appPubkey: 'app2', bunkerPubkey: 'bunker'),
        ]);
        repository.bunker.apps.toList().forEach(repository.bunker.enableApp);
        app1 = repository.bunker.apps.first;

        for (final (id, appPubkey, kind, status) in [
          ('note1', 'app1', 1, BunkerRequestStatus.pending),
          ('note2', 'app1', 1, BunkerRequestStatus.pending),
          ('note3', 'app1', 1, BunkerRequestStatus.pending),
          ('reaction', 'app1', 7, BunkerRequestStatus.pending),
          ('answered', 'app1', 1, BunkerRequestStatus.blocked),
          ('otherApp', 'app2', 1, BunkerRequestStatus.pending),
        ]) {
          await repository.requestLog.put(
            bunkerRequest(
              id: id,
              appPubkey: appPubkey,
              command: Nip46Commands.signEvent,
              params: [
                jsonEncode({'kind': kind, 'content': ''}),
              ],
              status: status,
            ),
          );
        }
      });

      Future<int> count(Rule rule, {Rule? replacing}) =>
          repository.countAnswerable(app1, rule, replacing: replacing);

      test('has those it matches, and changes nothing', () async {
        final rules = app1.rules;

        expect(await count(Rule(method: 'sign_event', kind: 1)), 3);
        expect(await count(Rule(method: 'sign_event')), 4);
        expect(await count(Rule(method: 'sign_event', kind: 3)), 0);
        expect(repository.bunker.apps.first.rules, rules);
      });

      test('leaves out those of a narrower ask rule, unless the rule takes '
          'its place', () async {
        final ask = Rule(method: 'sign_event', kind: 1, action: RuleAction.ask);
        repository.bunker.setRule(app: app1, rule: ask);
        final anyKind = Rule(method: 'sign_event');

        expect(await count(anyKind), 1);
        expect(await count(anyKind, replacing: ask), 4);
      });

      test('stops at what the quota of the rule has left', () async {
        final limited = Rule(
          method: 'sign_event',
          kind: 1,
          quota: (count: 3, period: QuotaPeriod.hour),
        );
        repository.bunker.restoreRuleUses(app1, limited, [DateTime.now()]);

        expect(await count(limited), 2);
      });

      test('is 0 for a disabled app, whose requests wait for it', () async {
        repository.bunker.disableApp(app1);

        expect(await count(Rule(method: 'sign_event')), 0);
      });
    });

    test('a quota counts what its rule allowed before a restart', () async {
      final rule = Rule(
        method: 'sign_event',
        kind: 1,
        quota: (count: 5, period: QuotaPeriod.hour),
      );
      setBunkerApps(repository, [
        nip46App(
          appPubkey: 'app1',
          bunkerPubkey: 'bunker',
          userPubkey: 'user',
          relays: const [],
          rules: [rule],
          isEnabled: true,
        ),
      ]);
      await repository.saveApps();
      final now = DateTime.now();
      final note = jsonEncode({'kind': 1, 'content': ''});
      for (final (id, minutesAgo, decision) in [
        ('recent', 10, RequestDecision.rule(rule)),
        ('older', 50, RequestDecision.rule(rule)),
        ('beforeThePeriod', 70, RequestDecision.rule(rule)),
        ('byTheUser', 5, RequestDecision.user),
        (
          'beforeTheQuota',
          5,
          RequestDecision.rule(Rule(method: 'sign_event', kind: 1)),
        ),
      ]) {
        final date = now.subtract(Duration(minutes: minutesAgo));
        await repository.requestLog.put(
          bunkerRequest(
              id: id,
              appPubkey: 'app1',
              command: Nip46Commands.signEvent,
              params: [note],
              status: BunkerRequestStatus.processed,
              date: date,
            )
            ..decision = decision
            ..answeredAt = date,
        );
      }

      final restarted = testRepository(relayManager: relayManager);
      await restarted.open(storage);

      final app = restarted.bunker.apps.single;
      expect(restarted.bunker.ruleUses(app, rule), 2);
    });
  });

  test('the pending requests of Android apps go when Peridot stops', () async {
    final user = Bip340.generateKeyPair();
    repository.bunker.addPrivateKey(user.privateKey);
    final android = repository.bunker.connectAndroidApp(
      connection: const Nip55Connection(
        package: 'com.example.app',
        certificate: 'c0ffee',
      ),
      userPubkey: user.publicKey,
    );
    AppRequest ask(String id) => AppRequest(
      id: id,
      appId: android.id,
      origin: const Nip55Origin(),
      command: Nip46Commands.signEvent,
      params: const ['{"kind":1}'],
    );
    final log = repository.requestLog;
    await log.put(BunkerRequest(originalRequest: ask('pending')));
    await log.put(
      BunkerRequest(
        originalRequest: ask('answered'),
        status: BunkerRequestStatus.processed,
      ),
    );
    await log.put(bunkerRequest(id: 'nip46'));
    await repository.saveApps();

    final restarted = testRepository(relayManager: relayManager);
    await restarted.open(storage);

    final kept = await restarted.requestLog.find(const RequestQuery());
    expect(
      {for (final request in kept) request.originalRequest.id},
      {'answered', 'nip46'},
    );
  });
}
