import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:nostr_bunker/nostr_bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';

/// Sets the `static late final` dependencies of [Repository], once per file.
/// Nothing asks a relay.
RelayManager setUpRepositoryDependencies() {
  final relayManager = RelayManager(
    nostrTransportFactory: webSocketTransportFactory(),
  );
  final relayReqs = RelayReqs(
    relayManager: relayManager,
    eventVerifier: Bip340EventVerifier(),
  );
  Repository.bunker = Bunker(
    relayReqs: relayReqs,
    relayPublishes: RelayPublishes(relayManager: relayManager),
    signerFactory: const Bip340SignerFactory(),
    defaultBunkerRelays: const [],
  );
  Repository.metadataFetcher = MetadataFetcher(
    reqs: relayReqs,
    relays: const [],
  );
  Repository.contactListFetcher = OutboxFetcher(
    reqs: relayReqs,
    kind: 3,
    relays: const [],
  );
  return relayManager;
}

void setBunkerApps(List<App> apps) {
  final bunker = Repository.bunker;
  for (final app in bunker.apps.toList()) {
    bunker.removeApp(app);
  }
  apps.forEach(bunker.addApp);
}

Nip46Request nip46Request({
  required String id,
  String appPubkey = 'app',
  String bunkerPubkey = 'bunker',
  Nip46Commands command = Nip46Commands.ping,
  List<String> params = const [],
  bool useNip44 = true,
}) {
  return Nip46Request(
    id: id,
    command: command,
    params: params,
    appPubkey: appPubkey,
    bunkerPubkey: bunkerPubkey,
    useNip44: useNip44,
  );
}

BunkerRequest bunkerRequest({
  required String id,
  String appPubkey = 'app',
  BunkerRequestStatus status = BunkerRequestStatus.pending,
}) {
  return BunkerRequest(
    originalRequest: nip46Request(id: id, appPubkey: appPubkey),
    status: status,
  );
}

App app({
  required String appPubkey,
  required String bunkerPubkey,
  String userPubkey = 'user',
  String? name,
}) {
  return App(
    appPubkey: appPubkey,
    bunkerPubkey: bunkerPubkey,
    userPubkey: userPubkey,
    name: name,
    relays: ['wss://relay.example.com'],
    permissions: [Permission(command: 'ping')],
  );
}
