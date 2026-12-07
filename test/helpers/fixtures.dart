import 'dart:typed_data';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/event_lookup.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/services/remote_signers.dart';

/// A new repository, whose storage is still to [Repository.open]. Nothing
/// asks a relay, and app pictures come from [downloadAppImage] only.
Repository testRepository({
  RelayManager? relayManager,
  RemoteSigners? remoteSigners,
  MetadataFetcher? metadataFetcher,
  CurrentEventLookup? lookUpCurrentEvent,
  Future<Uint8List?> Function(String url)? downloadAppImage,
}) {
  relayManager ??= RelayManager(
    nostrTransportFactory: webSocketTransportFactory(),
  );
  final relayReqs = RelayReqs(
    relayManager: relayManager,
    eventVerifier: Bip340EventVerifier(),
  );
  final relayPublishes = RelayPublishes(relayManager: relayManager);
  return Repository(
    bunker: Bunker(
      relayReqs: relayReqs,
      relayPublishes: relayPublishes,
      signerFactory: const Bip340SignerFactory(),
      defaultBunkerRelays: const [],
    ),
    remoteSigners:
        remoteSigners ??
        RemoteSigners(
          relayReqs: relayReqs,
          relayPublishes: relayPublishes,
          signerFactory: const Bip340SignerFactory(),
        ),
    metadataFetcher:
        metadataFetcher ?? MetadataFetcher(reqs: relayReqs, relays: const []),
    lookUpCurrentEvent:
        lookUpCurrentEvent ??
        (kind, pubkey, {dTag, before}) async =>
            const EventUnavailable('no relay'),
    downloadAppImage: downloadAppImage ?? (_) async => null,
  );
}

void setBunkerApps(Repository repository, List<App> apps) {
  final bunker = repository.bunker;
  for (final app in bunker.apps.toList()) {
    bunker.removeApp(app);
  }
  apps.forEach(bunker.addApp);
}

AppRequest nip46Request({
  required String id,
  String appPubkey = 'app',
  String bunkerPubkey = 'bunker',
  Nip46Commands command = Nip46Commands.ping,
  List<String> params = const [],
  bool useNip44 = true,
  String? raw,
  String? appId,
}) {
  return AppRequest(
    id: id,
    appId: appId ?? Nip46Connection.idOf(appPubkey, bunkerPubkey),
    origin: Nip46Origin(
      appPubkey: appPubkey,
      bunkerPubkey: bunkerPubkey,
      useNip44: useNip44,
    ),
    command: command,
    params: params,
    raw: raw,
  );
}

BunkerRequest bunkerRequest({
  required String id,
  String appPubkey = 'app',
  String bunkerPubkey = 'bunker',
  BunkerRequestStatus status = BunkerRequestStatus.pending,
  Nip46Commands command = Nip46Commands.ping,
  List<String> params = const [],
  String? raw,
  DateTime? date,
}) {
  return BunkerRequest(
    originalRequest: nip46Request(
      id: id,
      appPubkey: appPubkey,
      bunkerPubkey: bunkerPubkey,
      command: command,
      params: params,
      raw: raw,
    ),
    date: date,
    status: status,
  );
}

App app({
  required String appPubkey,
  required String bunkerPubkey,
  String userPubkey = 'user',
  String? name,
  String? image,
}) {
  return nip46App(
    appPubkey: appPubkey,
    bunkerPubkey: bunkerPubkey,
    userPubkey: userPubkey,
    name: name,
    image: image,
    relays: ['wss://relay.example.com'],
    rules: [Rule(method: 'ping')],
  );
}

/// An app connected over relays.
App nip46App({
  required String appPubkey,
  required String bunkerPubkey,
  required String userPubkey,
  required List<String> relays,
  List<String> previousRelays = const [],
  bool listenOnUserPubkey = false,
  String? name,
  String? url,
  String? image,
  List<Rule> rules = const [],
  bool isEnabled = false,
  bool removeClientTag = false,
}) => App(
  connection: Nip46Connection(
    appPubkey: appPubkey,
    bunkerPubkey: bunkerPubkey,
    relays: relays,
    previousRelays: previousRelays,
    listenOnUserPubkey: listenOnUserPubkey,
  ),
  userPubkey: userPubkey,
  name: name,
  url: url,
  image: image,
  rules: rules,
  isEnabled: isEnabled,
  removeClientTag: removeClientTag,
);

extension Nip46AppRequest on AppRequest {
  Nip46Origin get nip46 => origin as Nip46Origin;
}

extension Nip46App on App {
  Nip46Connection get nip46 => connection as Nip46Connection;

  App withNip46({List<String>? relays, bool? listenOnUserPubkey}) => copyWith(
    connection: nip46.copyWith(
      relays: relays,
      listenOnUserPubkey: listenOnUserPubkey,
    ),
  );
}
