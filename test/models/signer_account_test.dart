import 'dart:convert';

import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_nip46/dostr_nip46.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/models/signer_account.dart';

void main() {
  const pubkey =
      'a0b1c2d3e4f5a6b7c8d9e0f1a2b3c4d5e6f7a8b9c0d1e2f3a4b5c6d7e8f9a0b1';

  SignerAccount? saveAndRead(SignerAccount account) =>
      SignerAccount.fromJson(jsonDecode(jsonEncode(account.toJson())));

  test('a browser extension account survives a save', () {
    final read = saveAndRead(const Nip07Account(pubkey));

    expect(read, isA<Nip07Account>());
    expect(read!.pubkey, pubkey);
  });

  test('a remote signer account keeps its connection', () {
    final connection = BunkerConnection(
      privateKey: 'f' * 64,
      remotePubkey: 'e' * 64,
      relays: [RelayUrl.parse('wss://relay.example.com')],
    );

    final read = saveAndRead(Nip46Account(pubkey, connection: connection));

    expect(read, isA<Nip46Account>());
    final restored = (read! as Nip46Account).connection;
    expect(read.pubkey, pubkey);
    expect(restored.privateKey, connection.privateKey);
    expect(restored.remotePubkey, connection.remotePubkey);
    expect(restored.relays, connection.relays);
  });

  test('a signer app account keeps its package, or none', () {
    final read = saveAndRead(
      const Nip55Account(pubkey, package: 'com.greenart7c3.nostrsigner'),
    );
    final withoutPackage = saveAndRead(const Nip55Account(pubkey));

    expect((read! as Nip55Account).package, 'com.greenart7c3.nostrsigner');
    expect((withoutPackage! as Nip55Account).package, isNull);
  });

  test('a type from a newer version reads as null', () {
    expect(SignerAccount.fromJson({'type': 'nip99', 'pubkey': pubkey}), isNull);
  });
}
