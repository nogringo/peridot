import 'dart:convert';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_nip44/dostr_nip44.dart';
import 'package:dostr_nip49/dostr_nip49.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/models/backup.dart';
import 'package:peridot/models/signer_account.dart';

import '../helpers/fixtures.dart';

void main() {
  final account = Bip340.generateKeyPair();
  final bunkerKey = Bip340.generateKeyPair();
  final rule = Rule(
    method: 'sign_event',
    kind: 1,
    tags: [
      ['t', 'nostr'],
    ],
    quota: (count: 3, period: QuotaPeriod.hour),
  );
  final backup = Backup(
    createdAt: DateTime(2026, 12, 7, 15, 30),
    pubkeys: [account.publicKey, 'extension'],
    accountNames: {account.publicKey: 'Work'},
    privateKeys: [account.privateKey, bunkerKey.privateKey],
    signerAccounts: const [Nip07Account('extension')],
    apps: [
      nip46App(
        appPubkey: 'app',
        bunkerPubkey: bunkerKey.publicKey,
        userPubkey: account.publicKey,
        relays: ['wss://relay.example.com'],
        name: 'Alpha',
        rules: [rule],
        isEnabled: true,
      ),
    ],
    defaultBunkerRelays: const ['wss://default.example.com'],
  );
  late String content;

  setUpAll(() async => content = await backup.encrypt('right'));

  Matcher throwsBackupError(BackupError error) =>
      throwsA(isA<BackupException>().having((e) => e.error, 'error', error));

  String edited(Map<String, Object?> values) =>
      jsonEncode({...jsonDecode(content) as Map, ...values});

  test('a backup comes back whole with its password', () async {
    final opened = await EncryptedBackup.parse(content).decrypt('right');

    expect(opened.createdAt, backup.createdAt);
    expect(opened.pubkeys, backup.pubkeys);
    expect(opened.accountNames, backup.accountNames);
    expect(opened.privateKeys, backup.privateKeys);
    expect(opened.signerAccounts.single, isA<Nip07Account>());
    expect(opened.apps.single.toJson(), backup.apps.single.toJson());
    expect(opened.apps.single.rules, [rule]);
    expect(opened.defaultBunkerRelays, backup.defaultBunkerRelays);
  });

  test('a backup made before accounts had names still opens', () async {
    final file = jsonDecode(content) as Map;
    final key = await Ncryptsec.tryDecode(file['key'])!.decrypt('right');
    final publicKey = Bip340.getPublicKey(key);
    final json = jsonDecode(
      Nip44.decryptMessage(
        file['data'],
        recipientPrivateKey: key,
        senderPublicKey: publicKey,
      ),
    ) as Map;
    json.remove('accountNames');
    final old = edited({
      'data': Nip44.encryptMessage(
        jsonEncode(json),
        senderPrivateKey: key,
        recipientPublicKey: publicKey,
      ),
    });

    final opened = await EncryptedBackup.parse(old).decrypt('right');

    expect(opened.pubkeys, backup.pubkeys);
    expect(opened.accountNames, isEmpty);
  });

  test('a backup file shows nothing of what it holds', () {
    for (final secret in [
      account.privateKey,
      account.publicKey,
      bunkerKey.privateKey,
      'Alpha',
      'Work',
      'example.com',
    ]) {
      expect(content, isNot(contains(secret)));
    }
  });

  test('a wrong password opens nothing', () async {
    await expectLater(
      EncryptedBackup.parse(content).decrypt('wrong'),
      throwsBackupError(BackupError.wrongPassword),
    );
  });

  test('a damaged backup is refused', () async {
    final data = (jsonDecode(content) as Map)['data'] as String;
    final flipped = data[200] == 'A' ? 'B' : 'A';
    final damaged = edited({'data': data.replaceRange(200, 201, flipped)});

    await expectLater(
      EncryptedBackup.parse(damaged).decrypt('right'),
      throwsBackupError(BackupError.notABackup),
    );
  });

  test('other files are refused before the password', () {
    for (final other in [
      '',
      'hello',
      '[]',
      '{}',
      edited({'type': 'other'}),
      edited({'key': 'ncryptsec1'}),
      edited({'data': null}),
    ]) {
      expect(
        () => EncryptedBackup.parse(other),
        throwsBackupError(BackupError.notABackup),
        reason: other,
      );
    }
  });

  test('a backup of a newer Peridot asks for an update', () {
    expect(
      () => EncryptedBackup.parse(edited({'version': 2, 'key': null})),
      throwsBackupError(BackupError.tooRecent),
    );
  });
}
