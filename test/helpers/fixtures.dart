import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/services/remote_signers.dart';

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
  final relayPublishes = RelayPublishes(relayManager: relayManager);
  Repository.bunker = Bunker(
    relayReqs: relayReqs,
    relayPublishes: relayPublishes,
    signerFactory: const Bip340SignerFactory(),
    defaultBunkerRelays: const [],
  );
  Repository.remoteSigners = RemoteSigners(
    relayReqs: relayReqs,
    relayPublishes: relayPublishes,
    signerFactory: const Bip340SignerFactory(),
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
  String? raw,
}) {
  return Nip46Request(
    id: id,
    command: command,
    params: params,
    appPubkey: appPubkey,
    bunkerPubkey: bunkerPubkey,
    useNip44: useNip44,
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
}) {
  return App(
    appPubkey: appPubkey,
    bunkerPubkey: bunkerPubkey,
    userPubkey: userPubkey,
    name: name,
    relays: ['wss://relay.example.com'],
    rules: [Rule(method: 'ping')],
  );
}
