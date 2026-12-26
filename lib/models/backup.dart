import 'dart:convert';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_nip44/dostr_nip44.dart';
import 'package:dostr_nip49/dostr_nip49.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/models/signer_account.dart';

/// The accounts, the apps with their rules, and the default relays: what
/// another device needs to take over. Not the log, nor the settings of the
/// device. It holds private keys, so it is only written by [encrypt].
class Backup {
  final DateTime createdAt;

  /// The accounts, whose keys are in [privateKeys] or [signerAccounts].
  final List<String> pubkeys;

  /// See [Repository.accountNames].
  final Map<String, String> accountNames;

  /// See [Bunker.privateKeys].
  final List<String> privateKeys;
  final List<SignerAccount> signerAccounts;
  final List<App> apps;
  final List<String> defaultBunkerRelays;

  const Backup({
    required this.createdAt,
    required this.pubkeys,
    required this.accountNames,
    required this.privateKeys,
    required this.signerAccounts,
    required this.apps,
    required this.defaultBunkerRelays,
  });

  factory Backup._fromJson(Map<String, dynamic> json) => Backup(
    createdAt: DateTime.fromMillisecondsSinceEpoch(json['createdAt']),
    pubkeys: List<String>.from(json['pubkeys']),
    // missing from the backups of Peridot 1.11 and older
    accountNames: Map<String, String>.from(json['accountNames'] ?? const {}),
    privateKeys: List<String>.from(json['privateKeys']),
    signerAccounts: [
      for (final account in json['signerAccounts'])
        ?SignerAccount.fromJson(account),
    ],
    apps: [for (final app in json['apps']) App.fromJson(app)],
    defaultBunkerRelays: List<String>.from(json['defaultBunkerRelays']),
  );

  Map<String, dynamic> _toJson() => {
    'createdAt': createdAt.millisecondsSinceEpoch,
    'pubkeys': pubkeys,
    'accountNames': accountNames,
    'privateKeys': privateKeys,
    'signerAccounts': [for (final account in signerAccounts) account.toJson()],
    'apps': [for (final app in apps) app.toJson()],
    'defaultBunkerRelays': defaultBunkerRelays,
  };

  /// The content of a backup file, which [EncryptedBackup.parse] reads.
  Future<String> encrypt(String password) async {
    final key = Bip340.generateKeyPair();
    final encryptedKey = await Ncryptsec.encrypt(key.privateKey, password);
    return jsonEncode({
      'type': EncryptedBackup._type,
      'version': EncryptedBackup._version,
      'key': encryptedKey.encode(),
      'data': Nip44.encryptMessage(
        jsonEncode(_toJson()),
        senderPrivateKey: key.privateKey,
        recipientPublicKey: key.publicKey,
      ),
    });
  }
}

enum BackupError {
  notABackup,

  /// A newer Peridot made it.
  tooRecent,
  wrongPassword,
}

class BackupException implements Exception {
  final BackupError error;

  const BackupException(this.error);

  @override
  String toString() => 'BackupException: ${error.name}';
}

/// A [Backup] as its file holds it. A key made for the file encrypts it to
/// itself (NIP-44), and the password encrypts that key (NIP-49).
class EncryptedBackup {
  static const _type = 'peridot-backup';

  /// To raise when an older Peridot would misread the backup.
  static const _version = 1;

  final Ncryptsec _key;
  final String _data;

  const EncryptedBackup._(this._key, this._data);

  /// Throws a [BackupException] when [content] is not a backup this version
  /// can read.
  factory EncryptedBackup.parse(String content) {
    final Object? json;
    try {
      json = jsonDecode(content);
    } on FormatException {
      throw const BackupException(BackupError.notABackup);
    }
    switch (json) {
      case {'type': _type, 'version': final int version}
          when version > _version:
        throw const BackupException(BackupError.tooRecent);
      case {'type': _type, 'key': final String key, 'data': final String data}:
        if (Ncryptsec.tryDecode(key) case final key?) {
          return EncryptedBackup._(key, data);
        }
    }
    throw const BackupException(BackupError.notABackup);
  }

  /// Throws a [BackupException] when [password] is wrong or the backup is
  /// damaged.
  Future<Backup> decrypt(String password) async {
    try {
      // a higher cost, which Peridot never uses, could take all the memory
      final privateKey = await _key.decrypt(
        password,
        maxLogN: Ncryptsec.defaultLogN,
      );
      final json = Nip44.decryptMessage(
        _data,
        recipientPrivateKey: privateKey,
        senderPublicKey: Bip340.getPublicKey(privateKey),
      );
      return Backup._fromJson(jsonDecode(json));
    } on Nip49WrongPasswordException {
      throw const BackupException(BackupError.wrongPassword);
    } catch (_) {
      throw const BackupException(BackupError.notABackup);
    }
  }
}
