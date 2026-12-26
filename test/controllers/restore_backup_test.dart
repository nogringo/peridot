import 'dart:convert';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/config.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/signer_account.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../helpers/fixtures.dart';

void main() {
  late RelayManager relayManager;
  late Repository old;
  late Repository repository;
  late AppStorage storage;

  final account = Bip340.generateKeyPair();
  final bunkerKey = Bip340.generateKeyPair();
  final nip46 = nip46App(
    appPubkey: 'app',
    bunkerPubkey: bunkerKey.publicKey,
    userPubkey: account.publicKey,
    relays: ['wss://relay.example.com'],
    name: 'Alpha',
    rules: [Rule(method: 'sign_event', kind: 1)],
    isEnabled: true,
  );
  final nip55 = App(
    connection: const Nip55Connection(package: 'com.app', certificate: 'c'),
    userPubkey: account.publicKey,
  );

  setUpAll(
    () => relayManager = RelayManager(
      nostrTransportFactory: webSocketTransportFactory(),
    ),
  );

  tearDownAll(() => relayManager.dispose());

  Future<Repository> open(AppStorage storage) async {
    final repository = testRepository(relayManager: relayManager);
    await repository.open(storage);
    return repository;
  }

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    old = await open(SqliteAppStorage.inMemory());
    old.bunker.defaultBunkerRelays.add('wss://default.example.com');
    await old.addAccount(account.privateKey);
    await old.renameAccount(account.publicKey, 'Work');
    old.bunker.addAll(
      privateKeys: [bunkerKey.privateKey],
      apps: [nip46, nip55],
    );

    FlutterSecureStorage.setMockInitialValues({});
    storage = SqliteAppStorage.inMemory();
    repository = await open(storage);
  });

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('a new Peridot gets everything, and keeps it', () async {
    repository.bunker.defaultBunkerRelays.add('wss://other.example.com');
    var changes = 0;
    repository.bunker.changes.listen((_) => changes++);

    await repository.restoreBackup(old.createBackup());
    await pumpEventQueue();

    expect(changes, 1);
    final stored = await const FlutterSecureStorage().read(
      key: StorageKeys.privateKeys,
    );
    expect(jsonDecode(stored!), [account.privateKey, bunkerKey.privateKey]);

    final restarted = await open(storage);
    expect(restarted.usersPubkeys, {account.publicKey});
    expect(restarted.accountNames, {account.publicKey: 'Work'});
    expect(
      [for (final app in restarted.bunker.apps) app.toJson()],
      [nip46.toJson(), nip55.toJson()],
    );
    expect(restarted.bunker.defaultBunkerRelays, ['wss://default.example.com']);
  });

  test('what is already here stays as it is', () async {
    await repository.addAccount(account.privateKey);
    await repository.renameAccount(account.publicKey, 'Mine');
    final edited = nip46.copyWith(name: 'Renamed', rules: []);
    repository.bunker
      ..defaultBunkerRelays.add('wss://other.example.com')
      ..addAll(privateKeys: [bunkerKey.privateKey], apps: [edited]);

    final (:missing, :hasOthers) = repository.compareBackup(old.createBackup());
    expect(missing.pubkeys, isEmpty);
    expect(missing.apps.single.id, nip55.id);
    expect(hasOthers, isFalse);

    await repository.restoreBackup(old.createBackup());

    expect(repository.accountNames, {account.publicKey: 'Mine'});
    expect(repository.bunker.apps.first.toJson(), edited.toJson());
    expect(repository.bunker.apps, hasLength(2));
    expect(repository.bunker.defaultBunkerRelays, ['wss://other.example.com']);
  });

  test('an account that has a signer here keeps it', () async {
    final signer = const Bip340SignerFactory().create(account.privateKey);
    await repository.addSignerAccount(Nip07Account(account.publicKey), signer);

    await repository.restoreBackup(old.createBackup());

    expect(repository.bunker.signerOf(account.publicKey), signer);
    expect(repository.bunker.privateKeys, [bunkerKey.privateKey]);
    expect(repository.bunker.apps, hasLength(2));
  });

  test('what only works on another system is left out', () async {
    final extension = Bip340.generateKeyPair();
    await old.addSignerAccount(
      Nip07Account(extension.publicKey),
      const Bip340SignerFactory().create(extension.privateKey),
    );
    old.bunker.addApp(
      nip46App(
        appPubkey: 'other',
        bunkerPubkey: bunkerKey.publicKey,
        userPubkey: extension.publicKey,
        relays: ['wss://relay.example.com'],
      ),
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;

    final (:missing, :hasOthers) = repository.compareBackup(old.createBackup());

    expect(missing.pubkeys, [account.publicKey]);
    expect(missing.signerAccounts, isEmpty);
    expect(missing.apps.single.id, nip46.id);
    expect(hasOthers, isTrue);
  });

  test('a signer app comes back on Android', () async {
    final other = Bip340.generateKeyPair();
    await old.addSignerAccount(
      Nip55Account(other.publicKey, package: 'com.signer'),
      const Bip340SignerFactory().create(other.privateKey),
    );

    await repository.restoreBackup(old.createBackup());

    expect(repository.usersPubkeys, {account.publicKey, other.publicKey});
    expect(repository.signerAccounts[other.publicKey], isA<Nip55Account>());
    expect(repository.bunker.signerOf(other.publicKey), isNotNull);
  });
}
