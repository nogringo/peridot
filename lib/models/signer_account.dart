import 'package:dostr_nip46/dostr_nip46.dart' show BunkerConnection;

/// An account whose private key stays in a signer, which the bunker asks to
/// sign, encrypt and decrypt.
sealed class SignerAccount {
  final String pubkey;

  const SignerAccount(this.pubkey);

  Map<String, dynamic> toJson();

  /// null for a type this version does not know
  static SignerAccount? fromJson(Map<String, dynamic> json) {
    final pubkey = json['pubkey'] as String;
    return switch (json['type']) {
      Nip07Account.type => Nip07Account(pubkey),
      Nip46Account.type => Nip46Account(
        pubkey,
        connection: BunkerConnection.fromJson(
          json['connection'] as Map<String, dynamic>,
        ),
      ),
      Nip55Account.type => Nip55Account(
        pubkey,
        package: json['package'] as String?,
      ),
      _ => null,
    };
  }
}

/// A browser extension (NIP-07).
final class Nip07Account extends SignerAccount {
  static const type = 'nip07';

  const Nip07Account(super.pubkey);

  @override
  Map<String, dynamic> toJson() => {'type': type, 'pubkey': pubkey};
}

/// A remote signer (NIP-46). Its [connection] holds a private key, so it is
/// saved as a secret.
final class Nip46Account extends SignerAccount {
  static const type = 'nip46';

  final BunkerConnection connection;

  const Nip46Account(super.pubkey, {required this.connection});

  @override
  Map<String, dynamic> toJson() => {
    'type': type,
    'pubkey': pubkey,
    'connection': connection.toJson(),
  };
}

/// An Android signer app (NIP-55). [package] targets the app the user logged
/// in with.
final class Nip55Account extends SignerAccount {
  static const type = 'nip55';

  final String? package;

  const Nip55Account(super.pubkey, {this.package});

  @override
  Map<String, dynamic> toJson() => {
    'type': type,
    'pubkey': pubkey,
    'package': ?package,
  };
}
