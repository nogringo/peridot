import 'package:dostr_core/dostr_core.dart';

/// How an app reaches the bunker, which tells apps apart by it.
sealed class AppConnection {
  const AppConnection();

  /// Reads the connection in the [json] of an app.
  factory AppConnection.fromJson(Map<String, dynamic> json) =>
      json.containsKey('package')
      ? Nip55Connection.fromJson(json)
      : Nip46Connection.fromJson(json);

  /// The `App.id` of the app that signs with [userPubkey].
  String appId(String userPubkey);

  /// What the json of the app holds of it.
  Map<String, dynamic> toJson();
}

/// An app that sends its requests over relays (NIP-46).
final class Nip46Connection extends AppConnection {
  final String appPubkey;

  /// The key the app sends its requests to, its own rather than the account.
  final String bunkerPubkey;

  final List<String> relays;

  /// The relays the app used before [relays] changed. The bunker keeps
  /// listening and answering there until the app sends `switch_relays`.
  final List<String> previousRelays;

  /// Also takes the requests sent to the account of the app instead of
  /// [bunkerPubkey], for the clients that address the wrong key. The relays of
  /// the app then see the user pubkey in the bunker REQ.
  final bool listenOnUserPubkey;

  Nip46Connection({
    required this.appPubkey,
    required this.bunkerPubkey,
    required List<String> relays,
    List<String> previousRelays = const [],
    this.listenOnUserPubkey = false,
  }) : relays = List.unmodifiable(relays),
       previousRelays = List.unmodifiable(previousRelays);

  Nip46Connection.fromJson(Map<String, dynamic> json)
    : this(
        appPubkey: json['appPubkey'],
        bunkerPubkey: json['bunkerPubkey'],
        relays: List<String>.from(json['relays']),
        previousRelays: List<String>.from(json['previousRelays'] ?? const []),
        listenOnUserPubkey: json['listenOnUserPubkey'] as bool? ?? false,
      );

  @override
  Map<String, dynamic> toJson() => {
    'appPubkey': appPubkey,
    'bunkerPubkey': bunkerPubkey,
    'relays': relays,
    'previousRelays': previousRelays,
    'listenOnUserPubkey': listenOnUserPubkey,
  };

  /// The same for any account, so the app can move to another one. [appPubkey]
  /// alone does not tell apps apart: a client can connect twice with the same
  /// key.
  @override
  String appId(String userPubkey) => idOf(appPubkey, bunkerPubkey);

  static String idOf(String appPubkey, String bunkerPubkey) =>
      '$appPubkey-$bunkerPubkey';

  /// The keys stay, since they make the [appId]. The bunker sets
  /// [previousRelays] itself.
  Nip46Connection copyWith({List<String>? relays, bool? listenOnUserPubkey}) =>
      Nip46Connection(
        appPubkey: appPubkey,
        bunkerPubkey: bunkerPubkey,
        relays: relays ?? this.relays,
        previousRelays: previousRelays,
        listenOnUserPubkey: listenOnUserPubkey ?? this.listenOnUserPubkey,
      );

  /// This connection in place of [current]: the app may still be on any relay
  /// that [current] used.
  Nip46Connection replacing(Nip46Connection current) =>
      _withAppOn([...current.previousRelays, ...current.relays]);

  /// This connection once a `switch_relays` moved the app to [answered].
  Nip46Connection withAppMovedTo(List<String> answered) => _withAppOn(answered);

  Nip46Connection _withAppOn(List<String> appRelays) {
    final kept = relayUrls(relays).toSet();
    return Nip46Connection(
      appPubkey: appPubkey,
      bunkerPubkey: bunkerPubkey,
      relays: relays,
      previousRelays: [
        for (final relay in relayUrls(appRelays).toSet())
          if (!kept.contains(relay)) relay,
      ],
      listenOnUserPubkey: listenOnUserPubkey,
    );
  }
}

/// An app of this Android device, which asks Peridot directly (NIP-55).
final class Nip55Connection extends AppConnection {
  /// Such as `com.example.app`.
  final String package;

  /// The SHA-256 of the certificate that signs [package], in hex. Another app
  /// can take the same package once this one is uninstalled, but not its
  /// certificate.
  final String certificate;

  const Nip55Connection({required this.package, required this.certificate});

  Nip55Connection.fromJson(Map<String, dynamic> json)
    : this(package: json['package'], certificate: json['certificate']);

  @override
  Map<String, dynamic> toJson() => {
    'package': package,
    'certificate': certificate,
  };

  /// One for each account: the app says which one it asks for, and expects its
  /// signature.
  @override
  String appId(String userPubkey) => '$package-$certificate-$userPubkey';
}

/// Those of [urls] that are relay urls, normalized.
Iterable<RelayUrl> relayUrls(Iterable<String> urls) =>
    urls.map(RelayUrl.tryParse).nonNulls;
