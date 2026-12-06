import 'dart:async';
import 'dart:convert';

import 'package:dostr_core/dostr_core.dart';
import 'package:peridot/bunker/app.dart';
import 'package:peridot/bunker/app_connection.dart';
import 'package:peridot/bunker/bunker_url.dart';
import 'package:peridot/bunker/nip46_parser.dart';
import 'package:peridot/bunker/nip46_request.dart';
import 'package:peridot/utils/generate_secret.dart';

/// Carries the requests of the apps to the bunker, and its answers back, over
/// relays. It decides nothing: the bunker does, with the rules of the app.
class Nip46Transport {
  final RelayReqs _relayReqs;
  final RelayPublishes _relayPublishes;

  /// How long a relay that stopped serving its REQ waits for a new one, such
  /// as a relay that dostr_core gave up reconnecting to. Keep it above the
  /// `unreachableRelayRetryAfter` of the [RelayManager], which ends at once a
  /// REQ to a relay it just failed to reach.
  final Duration _relayRetryDelay;

  /// The apps of the bunker, as they are now. Call [refresh] once they changed.
  final List<App> _apps;

  /// The signers of the bunker by pubkey, as they are now.
  final Map<String, NostrSigner> _signers;

  /// Gets each request the bunker can run, with its app.
  final Future<void> Function(Nip46Request request, App app) _onRequest;

  bool _started = false;
  bool _disposed = false;

  /// The REQ of each relay, for the pubkeys it listens to there
  final Map<RelayUrl, ({RelayReq req, Set<String> pubkeys})> _relayListeners =
      {};

  /// The relays that stopped serving their REQ, until they get a new one
  final Map<RelayUrl, Timer> _relayRetries = {};

  /// bunker url -> the REQ and the key waiting for its app
  final Map<String, ({RelayReq req, String bunkerPubkey})> _pendingBunkerUrls =
      {};

  static const _maxSeenRequests = 1000;
  final _seenRequestIds = <String>{};

  // kind 24133 is ephemeral but some relays keep it: older requests are skipped, with room for skewed clocks
  static const _maxRequestAge = Duration(minutes: 5);

  Nip46Transport({
    required this._relayReqs,
    required this._relayPublishes,
    required this._relayRetryDelay,
    required this._apps,
    required this._signers,
    required this._onRequest,
  });

  bool get isStarted => _started;

  /// Listens to the requests of the apps, or listens again if already started.
  void start() {
    _started = true;
    _listenSigningRequests(everywhere: true);
  }

  Future<void> stop() async {
    _started = false;
    await Future.wait([
      for (final relay in [..._relayListeners.keys]) _stopListening(relay),
    ]);
  }

  /// Listens to the apps as they are now, if started.
  void refresh() {
    if (_started) _listenSigningRequests();
  }

  /// Opens a REQ on each relay whose pubkeys changed, or on every relay with
  /// [everywhere], and closes the REQs of the relays no app uses anymore.
  void _listenSigningRequests({bool everywhere = false}) {
    final wanted = _signingPubkeysByRelay();
    for (final relay in [..._relayListeners.keys]) {
      if (!wanted.containsKey(relay)) unawaited(_stopListening(relay));
    }
    for (final MapEntry(key: relay, value: pubkeys) in wanted.entries) {
      final listened = _relayListeners[relay]?.pubkeys;
      if (everywhere ||
          listened == null ||
          listened.length != pubkeys.length ||
          !listened.containsAll(pubkeys)) {
        _listen(relay, pubkeys);
      }
    }
  }

  void _listen(RelayUrl relay, Set<String> pubkeys) {
    _relayRetries.remove(relay)?.cancel();
    final previous = _relayListeners[relay]?.req;

    final req = _relayReqs.req(
      relays: {
        relay: [_requestsFilter(pubkeys)],
      },
      closeOnEose: false,
    );
    _relayListeners[relay] = (req: req, pubkeys: pubkeys);

    // A failed response must not stop the bunker: the app only times out
    _newEvents(req).listen((event) => _handleRequestEvent(event).ignore());
    req.outcomesStream.listen((outcomes) {
      if (_isDropped(outcomes[relay])) _retryLater(relay, req);
    });

    // Closed once the new REQ is open, so no request is missed in between
    unawaited(previous?.close());
  }

  // dostr_core never sends a REQ again on a relay that ended it, such as one it gave up reconnecting to after an hour
  static bool _isDropped(RelayRequestOutcome? outcome) =>
      switch (outcome?.status) {
        null || RelayRequestStatus.pending || RelayRequestStatus.eose => false,
        _ => true,
      };

  void _retryLater(RelayUrl relay, RelayReq req) {
    if (!identical(_relayListeners[relay]?.req, req)) return;
    _relayRetries[relay] ??= Timer(_relayRetryDelay, () {
      if (_relayListeners[relay] case (:final pubkeys, req: _)) {
        _listen(relay, pubkeys);
      }
    });
  }

  Future<void> _stopListening(RelayUrl relay) async {
    _relayRetries.remove(relay)?.cancel();
    await _relayListeners.remove(relay)?.req.close();
  }

  static Filter _requestsFilter(Iterable<String> pubkeys) => Filter(
    kinds: [24133],
    pTags: pubkeys.toList(),
    since:
        DateTime.now().subtract(_maxRequestAge).millisecondsSinceEpoch ~/ 1000,
  );

  // Each relay only learns the pubkeys of the apps that use it
  Map<RelayUrl, Set<String>> _signingPubkeysByRelay() {
    final pubkeysByRelay = <RelayUrl, Set<String>>{};
    for (final App(:connection, :userPubkey) in _apps) {
      if (connection is! Nip46Connection) continue;
      for (final relay in _relaysOf(connection)) {
        final pubkeys = pubkeysByRelay.putIfAbsent(relay, () => {});
        pubkeys.add(connection.bunkerPubkey);
        if (connection.listenOnUserPubkey) pubkeys.add(userPubkey);
      }
    }
    return pubkeysByRelay;
  }

  static Set<RelayUrl> _relaysOf(Nip46Connection connection) =>
      relayUrls([...connection.relays, ...connection.previousRelays]).toSet();

  // dostr_core does not deduplicate: a request sent to several relays arrives once per relay
  Stream<Nip01Event> _newEvents(RelayReq req) =>
      req.events.map((received) => received.event).where(_isFirstSighting);

  bool _isFirstSighting(Nip01Event event) {
    if (!_seenRequestIds.add(event.id)) return false;
    if (_seenRequestIds.length > _maxSeenRequests) {
      _seenRequestIds.remove(_seenRequestIds.first);
    }
    return true;
  }

  Future<void> _handleRequestEvent(Nip01Event event) async {
    // Decrypting costs an ECDH, which the events of unknown apps do not get
    if (appOf(_apps, event.pubkey, event.getFirstTag('p') ?? '') == null) {
      return;
    }

    final message = await decryptNip46Message(signers: _signers, event: event);
    if (message == null) return;

    final app = appOf(_apps, message.appPubkey, message.bunkerPubkey);
    final connection = app?.connection;
    if (app == null || connection is! Nip46Connection) return;

    final Nip46Request request;
    try {
      request = toNip46Request(message);
    } on FormatException catch (e) {
      await _send(
        connection,
        bunkerPubkey: message.bunkerPubkey,
        requestId: message.id,
        useNip44: message.useNip44,
        error: e.message,
      );
      return;
    }
    await _onRequest(request, app);
  }

  /// Answers [request] of the app of [connection], with a [result] or an
  /// [error].
  Future<void> respond(
    Nip46Request request,
    Nip46Connection connection, {
    String? result,
    String? error,
  }) => _send(
    connection,
    bunkerPubkey: request.bunkerPubkey,
    requestId: request.id,
    useNip44: request.useNip44,
    result: result,
    error: error,
  );

  /// Tells the app of [connection] that it is connected, with the [secret] of
  /// its `nostrconnect://` link.
  Future<void> sendConnectSecret(Nip46Connection connection, String secret) =>
      _send(
        connection,
        bunkerPubkey: connection.bunkerPubkey,
        requestId: generateSecret(),
        useNip44: true,
        result: secret,
      );

  Future<void> _send(
    Nip46Connection connection, {
    required String bunkerPubkey,
    required String requestId,
    required bool useNip44,
    String? result,
    String? error,
  }) async {
    final bunkerSigner = _signers[bunkerPubkey];
    if (bunkerSigner == null || _disposed) return;

    final response = jsonEncode({
      'id': requestId,
      'result': ?result,
      'error': ?error,
    });

    final String content;
    if (useNip44) {
      content = await bunkerSigner.encryptNip44(
        plaintext: response,
        recipientPubkey: connection.appPubkey,
      );
    } else {
      // ignore: deprecated_member_use
      content = await bunkerSigner.encryptNip04(
        plaintext: response,
        recipientPubkey: connection.appPubkey,
      );
    }

    final responseEvent = await bunkerSigner.sign(
      Nip01Event(
        pubkey: bunkerPubkey,
        kind: 24133,
        tags: [
          ["p", connection.appPubkey],
        ],
        content: content,
      ),
    );

    if (_disposed) return;
    // Not awaited: the slowest relay would hold the request pending up to the publish timeout.
    _relayPublishes.publish(responseEvent, relays: _relaysOf(connection));
  }

  /// Waits for the first app that connects with [bunkerUrl], whose key is in
  /// [bunkerSigner]. [addApp] adds it to the bunker, then [onConnected] gets
  /// it. Until then, [cancelBunkerUrl] revokes the url.
  void awaitApp(
    BunkerUrl bunkerUrl, {
    required NostrSigner bunkerSigner,
    required App Function(
      Nip46Connection connection,
      ({String? name, String? url, String? image}) metadata,
    )
    addApp,
    void Function(App app)? onConnected,
  }) {
    final url = bunkerUrl.url;
    final bunkerPubkey = bunkerUrl.pubkey;
    final req = _relayReqs.req(
      relays: {
        for (final relay in relayUrls(bunkerUrl.relays))
          relay: [
            _requestsFilter([bunkerPubkey]),
          ],
      },
      closeOnEose: false,
    );
    _pendingBunkerUrls[url] = (req: req, bunkerPubkey: bunkerPubkey);

    _newEvents(req).listen((event) async {
      final message = await decryptNip46Message(
        signers: {bunkerPubkey: bunkerSigner},
        event: event,
      );

      if (message == null || message.method != 'connect') return;
      if (message.params.elementAtOrNull(1) != bunkerUrl.secret) return;
      if (_pendingBunkerUrls.remove(url) == null) return;
      unawaited(req.close());

      final connection = Nip46Connection(
        appPubkey: message.appPubkey,
        bunkerPubkey: bunkerPubkey,
        relays: bunkerUrl.relays,
      );
      final app = addApp(connection, connectClientMetadata(message.params));
      _send(
        connection,
        bunkerPubkey: bunkerPubkey,
        requestId: message.id,
        useNip44: message.useNip44,
        result: 'ack',
      ).ignore();

      // Not after the response, which can wait for a slow relay until it times out
      onConnected?.call(app);
    });
  }

  /// Revokes [bunkerUrl], a url of [awaitApp] that no app used yet, and
  /// returns its pubkey. Null when there is none.
  String? cancelBunkerUrl(String bunkerUrl) {
    final pending = _pendingBunkerUrls.remove(bunkerUrl);
    if (pending == null) return null;

    unawaited(pending.req.close());
    return pending.bunkerPubkey;
  }

  /// Closes the REQs. Await it before disposing the [RelayManager].
  Future<void> dispose() async {
    _disposed = true;
    final pendingUrls = [..._pendingBunkerUrls.values];
    _pendingBunkerUrls.clear();
    await Future.wait([
      stop(),
      for (final pending in pendingUrls) pending.req.close(),
    ]);
  }
}
