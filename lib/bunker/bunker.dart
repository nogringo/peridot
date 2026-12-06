import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:dostr_core/dostr_core.dart';
import 'package:peridot/bunker/app.dart';
import 'package:peridot/bunker/bunker_url.dart';
import 'package:peridot/bunker/decision.dart';
import 'package:peridot/bunker/nip46_parser.dart';
import 'package:peridot/bunker/nip46_request.dart';
import 'package:peridot/bunker/nostr_connect_url.dart';
import 'package:peridot/bunker/rule.dart';
import 'package:peridot/utils/generate_secret.dart';

export 'package:peridot/bunker/app.dart';
export 'package:peridot/bunker/bunker_url.dart';
export 'package:peridot/bunker/decision.dart';
export 'package:peridot/bunker/nip46_request.dart';
export 'package:peridot/bunker/nostr_connect_url.dart';
export 'package:peridot/bunker/rule.dart';

final _newAppRules = [
  for (final command in [
    Nip46Commands.connect,
    Nip46Commands.getPublicKey,
    Nip46Commands.ping,
  ])
    Rule(method: command.method),
];

class Bunker {
  final RelayReqs _relayReqs;
  final RelayPublishes _relayPublishes;
  final LocalSignerFactory _signerFactory;
  final DateTime Function() _clock;
  final List<App> _apps = [];
  final List<String> defaultBunkerRelays = [];

  /// The connected apps. Add, edit and remove them with the methods of the
  /// bunker, such as [addApp], [updateApp] and [removeApp].
  late final List<App> apps = UnmodifiableListView(_apps);

  bool _started = false;

  /// The REQ of each relay, for the pubkeys it listens to there
  final Map<RelayUrl, ({RelayReq req, Set<String> pubkeys})> _relayListeners =
      {};

  /// The relays that stopped serving their REQ, until they get a new one
  final Map<RelayUrl, Timer> _relayRetries = {};

  /// How long a relay that stopped serving its REQ waits for a new one, such
  /// as a relay that dostr_core gave up reconnecting to. Keep it above the
  /// `unreachableRelayRetryAfter` of the [RelayManager], which ends at once a
  /// REQ to a relay it just failed to reach.
  final Duration _relayRetryDelay;

  /// bunker url -> the REQ and the key waiting for its app
  final Map<String, ({RelayReq req, String bunkerPubkey})> _pendingBunkerUrls =
      {};

  // connected apps get the user pubkey once, even before being enabled, so their login completes
  final Set<String> _awaitingPublicKey = {};

  static const _maxSeenRequests = 1000;
  final _seenRequestIds = <String>{};

  // kind 24133 is ephemeral but some relays keep it: older requests are skipped, with room for skewed clocks
  static const _maxRequestAge = Duration(minutes: 5);

  bool _disposed = false;

  /// When the rules with a quota allowed a request, by [App.id]. Each rule
  /// gets the uses of its conditions, see [ruleUses].
  final Map<String, List<({Rule rule, List<DateTime> times})>> _ruleUses = {};

  /// Ends the rules that expire, see [_endExpiredRules].
  Timer? _expiryTimer;

  // a browser fires a timeout beyond 24.8 days at once
  static const _maxTimerDelay = Duration(days: 1);

  final _receivedRequestsController =
      StreamController<Nip46Request>.broadcast();
  final _pendingRequestsController = StreamController<Nip46Request>.broadcast();
  final _blockedRequestsController =
      StreamController<AnsweredRequest>.broadcast();
  final _processedRequestsController =
      StreamController<AnsweredRequest>.broadcast();
  final _changesController = StreamController<void>.broadcast();

  /// Each request of an app as it comes, before its app decides it.
  Stream<Nip46Request> get receivedRequestsStream =>
      _receivedRequestsController.stream;

  /// Trigger on new unprocessed request, to run with [processRequest] or to
  /// refuse with [rejectRequest]
  Stream<Nip46Request> get pendingRequestsStream =>
      _pendingRequestsController.stream;

  /// Trigger on a refused request, as it is answered with an error
  Stream<AnsweredRequest> get blockedRequestsStream =>
      _blockedRequestsController.stream;

  /// Trigger on new processed request
  Stream<AnsweredRequest> get processedRequestsStream =>
      _processedRequestsController.stream;

  /// Trigger when [apps] or [privateKeys] changed, so they can be saved.
  Stream<void> get changes => _changesController.stream;

  /// pubkey -> private key, of the accounts and of the connected apps
  final Map<String, String> _privateKeys = {};

  final Map<String, NostrSigner> _signers = {};

  /// The accounts of [addSigner], whose signers belong to the caller
  final Set<String> _externalSigners = {};

  /// The keys to save: the accounts and the keys of the connected apps.
  List<String> get privateKeys => _privateKeys.values.toList();

  bool get isStarted => _started;

  Bunker({
    required this._relayReqs,
    required this._relayPublishes,
    required this._signerFactory,
    this._relayRetryDelay = const Duration(minutes: 1),
    this._clock = DateTime.now,
    List<String> privateKeys = const <String>[],
    List<NostrSigner> signers = const <NostrSigner>[],
    List<App> apps = const <App>[],
    List<String> defaultBunkerRelays = const [
      "wss://promenade.fiatjaf.com",
      "wss://relay.ditto.pub",
      "wss://relay.primal.net",
    ],
  }) {
    _apps.addAll(apps);
    this.defaultBunkerRelays.addAll(defaultBunkerRelays);

    signers.forEach(addSigner);
    for (final privateKey in privateKeys) {
      _keepPrivateKey(privateKey);
    }
    _scheduleExpiry();
  }

  /// Gives [rule] to [app], in place of the rule with the same conditions or
  /// of [replacing], such as a rule the user edited. The pending requests it
  /// decides wait for [answerAsDecided].
  ///
  /// A rule with [Rule.expiresAt] keeps the rule it takes the place of, to
  /// give it back when it expires, see [Rule.replaced].
  void setRule({required App app, required Rule rule, Rule? replacing}) =>
      _editApp(
        app,
        (current) => current.copyWith(
          rules: current.rulesWith(rule, replacing: replacing),
        ),
      );

  /// Gives [app] the [allowEverythingRules] it has no rule with the same
  /// conditions for, and returns them. Its other rules stay and still win
  /// where they are narrower. The pending requests they decide wait for
  /// [answerAsDecided].
  List<Rule> allowEverything(App app) {
    final index = _indexOf(app);
    if (index == -1) return const [];
    final added = _apps[index].missingRules(allowEverythingRules);
    _editApp(app, (current) => current.withMissingRules(added));
    return added;
  }

  /// Removes the rule of [app] that has the conditions of [rule]. A rule with
  /// an end gives back the rule it replaced, see [Rule.replaced].
  void removeRule({required App app, required Rule rule}) => _editApp(
    app,
    (current) => current.copyWith(
      rules: [
        for (final existing in current.rules)
          if (!existing.hasSameConditions(rule))
            existing
          else
            ?existing.replaced,
      ],
    ),
  );

  void addPrivateKey(String privateKey) {
    _keepPrivateKey(privateKey);
    _changed();
  }

  /// Forgets the private key of [pubkey]. An account of [addSigner] goes with
  /// [removeSigner] instead.
  void removePrivateKey(String pubkey) {
    _forgetKey(pubkey);
    _changed();
  }

  /// Adds an account whose key stays in [signer], such as a hardware or a
  /// remote signer. [privateKeys] does not hold it, so add it again after a
  /// restart. The bunker never disposes it.
  ///
  /// Throws an [ArgumentError] when the bunker already has a key for its
  /// pubkey.
  void addSigner(NostrSigner signer) {
    if (_signers.containsKey(signer.publicKey)) {
      throw ArgumentError.value(
        signer.publicKey,
        'signer',
        'the bunker already has a key for this pubkey',
      );
    }
    _signers[signer.publicKey] = signer;
    _externalSigners.add(signer.publicKey);
  }

  /// Forgets the signer that [addSigner] gave for [pubkey], without disposing
  /// it, and returns it.
  NostrSigner? removeSigner(String pubkey) =>
      _externalSigners.remove(pubkey) ? _signers.remove(pubkey) : null;

  NostrSigner _keepPrivateKey(String privateKey) {
    final signer = _createSigner(privateKey);
    _privateKeys[signer.publicKey] = privateKey;
    return signer;
  }

  NostrSigner _createSigner(String privateKey) {
    final signer = _signerFactory.create(privateKey);
    final existing = _signers[signer.publicKey];
    if (existing == null) return _signers[signer.publicKey] = signer;

    unawaited(signer.dispose());
    if (_externalSigners.contains(signer.publicKey)) {
      throw ArgumentError(
        'the account of this private key has a signer, see removeSigner',
      );
    }
    return existing;
  }

  void _forgetKey(String pubkey) {
    if (_externalSigners.contains(pubkey)) return;
    _privateKeys.remove(pubkey);
    unawaited(_signers.remove(pubkey)?.dispose());
  }

  /// Adds [app], whose bunker key must be in [privateKeys], see
  /// [addPrivateKey]. Throws an [ArgumentError] when [apps] already has it.
  void addApp(App app) {
    if (_indexOf(app) != -1) {
      throw ArgumentError.value(
        app.appPubkey,
        'app',
        'already added, see updateApp',
      );
    }
    _apps.add(app);
    _refreshSigningRequests();
    _changed();
  }

  /// Replaces the app that has the [App.appPubkey] and [App.bunkerPubkey] of
  /// [app], such as `bunker.updateApp(app.copyWith(name: 'Renamed'))`.
  /// Resubscribes if what the app is listened to on changed, and emits
  /// [changes].
  ///
  /// The relays it leaves go to [App.previousRelays], until the app sends
  /// `switch_relays` and gets the new ones.
  ///
  /// Throws an [ArgumentError] when [App.userPubkey] moves to an account the
  /// bunker has no key for.
  void updateApp(App app) {
    final index = _indexOf(app);
    if (index != -1 && _apps[index].userPubkey != app.userPubkey) {
      _checkAccount(app.userPubkey);
    }
    _editApp(
      app,
      (current) => app._withPreviousRelays(
        _relaysLeft([...current.previousRelays, ...current.relays], app.relays),
      ),
    );
  }

  void enableApp(App app) =>
      _editApp(app, (current) => current.copyWith(isEnabled: true));

  void disableApp(App app) =>
      _editApp(app, (current) => current.copyWith(isEnabled: false));

  /// Removes [app] and forgets its bunker key, unless another app uses it.
  void removeApp(App app) {
    final index = _indexOf(app);
    if (index == -1) return;
    _apps.removeAt(index);
    _awaitingPublicKey.remove(app.bunkerPubkey);
    _ruleUses.remove(app.id);

    final keyStillUsed =
        app.bunkerPubkey == app.userPubkey ||
        _apps.any(
          (e) =>
              e.bunkerPubkey == app.bunkerPubkey ||
              e.userPubkey == app.bunkerPubkey,
        );
    if (!keyStillUsed) _forgetKey(app.bunkerPubkey);

    _refreshSigningRequests();
    _changed();
  }

  int _indexOf(App app) => _apps.indexWhere(
    (e) => e.appPubkey == app.appPubkey && e.bunkerPubkey == app.bunkerPubkey,
  );

  void _editApp(App app, App Function(App current) edit) {
    final index = _indexOf(app);
    if (index == -1) return;

    _apps[index] = edit(_apps[index]);
    _refreshSigningRequests();
    _changed();
  }

  /// Listens to the requests of [apps], or listens again if already started.
  void start() {
    _started = true;
    _listenSigningRequests(everywhere: true);
  }

  /// Stops answering the requests of [apps], until [start].
  Future<void> stop() async {
    _started = false;
    await Future.wait([
      for (final relay in [..._relayListeners.keys]) _stopListening(relay),
    ]);
  }

  void _refreshSigningRequests() {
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
    for (final app in _apps) {
      for (final relay in _appRelays(app)) {
        final pubkeys = pubkeysByRelay.putIfAbsent(relay, () => {});
        pubkeys.add(app.bunkerPubkey);
        if (app.listenOnUserPubkey) pubkeys.add(app.userPubkey);
      }
    }
    return pubkeysByRelay;
  }

  static Iterable<RelayUrl> _relayUrls(Iterable<String> urls) =>
      urls.map(RelayUrl.tryParse).nonNulls;

  static Set<RelayUrl> _appRelays(App app) =>
      _relayUrls([...app.relays, ...app.previousRelays]).toSet();

  static List<String> _relaysLeft(List<String> from, List<String> to) {
    final kept = _relayUrls(to).toSet();
    return [
      for (final relay in _relayUrls(from).toSet())
        if (!kept.contains(relay)) relay,
    ];
  }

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
    if (_findApp(event.pubkey, event.getFirstTag('p') ?? '') == null) return;

    final message = await decryptNip46Message(signers: _signers, event: event);
    if (message == null) return;

    final app = _findApp(message.appPubkey, message.bunkerPubkey);
    if (app == null) return;

    final Nip46Request request;
    try {
      request = toNip46Request(message);
    } on FormatException catch (e) {
      await _respond(
        app: app,
        bunkerPubkey: message.bunkerPubkey,
        requestId: message.id,
        useNip44: message.useNip44,
        error: e.message,
      );
      return;
    }
    _emit(_receivedRequestsController, request);

    if (_skipsPermissions(request, app)) {
      await processRequest(
        request,
        decision: RequestDecision.noPermissionNeeded,
      );
      return;
    }

    if (!await _answerAsDecided(request, app)) {
      _emit(_pendingRequestsController, request);
    }
  }

  /// Answers [request], a pending one, if the settings of its app decide it
  /// now, such as with a rule given since. Returns whether they did.
  Future<bool> answerAsDecided(Nip46Request request) async {
    final app = getApp(request);
    // a disabled app refuses everything: its pending requests wait for it
    if (app == null || !app.isEnabled) return false;
    return _answerAsDecided(request, app);
  }

  /// The answer the settings of the app of [request] give it now, without
  /// answering it, as [App.decide]. Null also when the rule that would allow
  /// it reached its quota.
  ({bool isAllowed, RequestDecision decision})? decide(Nip46Request request) {
    final app = getApp(request);
    return app == null ? null : _decide(request, app);
  }

  ({bool isAllowed, RequestDecision decision})? _decide(
    Nip46Request request,
    App app,
  ) {
    final decided = app.decide(request, time: _clock());
    if (decided case (isAllowed: true, decision: RequestDecision(:final rule?))
        when reachedQuota(app, rule)) {
      return null;
    }
    return decided;
  }

  Future<bool> _answerAsDecided(Nip46Request request, App app) async {
    // nothing awaits before the use is counted, so two requests cannot both take the last one
    switch (_decide(request, app)) {
      case null:
        return false;
      case (isAllowed: false, :final decision):
        await rejectRequest(
          request,
          decision: decision,
          error: 'Permission denied for ${request.commandString}',
        );
      case (isAllowed: true, :final decision):
        if (decision.rule case final rule? when rule.quota != null) {
          _usesOf(app, rule).add(_clock());
        }
        await processRequest(request, decision: decision);
    }
    return true;
  }

  /// How many requests [rule] of [app], or a rule with its conditions,
  /// allowed in the last period of its quota. Null without a quota.
  int? ruleUses(App app, Rule rule) {
    final quota = rule.quota;
    if (quota == null) return null;
    final since = _clock().subtract(quota.period.duration);
    final times = _usesOf(app, rule)
      ..removeWhere((time) => !time.isAfter(since));
    return times.length;
  }

  /// Whether [rule] of [app] allowed as many requests as its quota lets it.
  bool reachedQuota(App app, Rule rule) => switch (rule.quota) {
    final quota? => ruleUses(app, rule)! >= quota.count,
    null => false,
  };

  /// Counts [times] in the quota of [rule] of [app], such as the requests it
  /// allowed before the bunker started, which it does not keep.
  void restoreRuleUses(App app, Rule rule, Iterable<DateTime> times) =>
      _usesOf(app, rule).addAll(times);

  List<DateTime> _usesOf(App app, Rule rule) {
    final uses = _ruleUses.putIfAbsent(app.id, () => []);
    for (final use in uses) {
      if (use.rule.hasSameConditions(rule)) return use.times;
    }
    final times = <DateTime>[];
    uses.add((rule: rule, times: times));
    return times;
  }

  void _scheduleExpiry() {
    _expiryTimer?.cancel();
    if (_disposed) return;
    final next =
        [
          for (final app in _apps)
            for (final rule in app.rules) ?rule.expiresAt,
        ].fold<DateTime?>(
          null,
          (next, date) => next == null || date.isBefore(next) ? date : next,
        );
    if (next == null) return;
    final delay = next.difference(_clock());
    _expiryTimer = Timer(
      delay > _maxTimerDelay ? _maxTimerDelay : delay,
      _endExpiredRules,
    );
  }

  /// Gives the apps back the rules that their expired rules replaced, see
  /// [App.rulesAt]. Until then, the expired rules already decide nothing.
  void _endExpiredRules() {
    final now = _clock();
    var changed = false;
    for (final (i, app) in _apps.indexed) {
      if (!app.rules.any((rule) => rule.isExpiredAt(now))) continue;
      _apps[i] = app.copyWith(rules: app.rulesAt(now));
      changed = true;
    }
    if (changed) {
      _changed();
    } else {
      _scheduleExpiry();
    }
  }

  bool _skipsPermissions(Nip46Request request, App app) =>
      switch (request.command) {
        // they only touch the session of the app, never the account
        Nip46Commands.switchRelays || Nip46Commands.logout => true,
        Nip46Commands.getPublicKey => _awaitingPublicKey.remove(
          app.bunkerPubkey,
        ),
        _ => false,
      };

  /// Runs [request], typically a pending one the user accepted, and answers
  /// the app. The processed request it emits holds what was run, such as the
  /// event signed without its client tag.
  Future<void> processRequest(
    Nip46Request request, {
    required RequestDecision decision,
  }) async {
    final app = getApp(request);
    if (app == null) return;

    final userSigner = _signers[app.userPubkey];
    var ran = request;
    String? result;
    String? error;
    if (userSigner == null) {
      error = 'The bunker has no key for this account';
    } else {
      try {
        // at signing, so a request waiting for the user gets the setting it is allowed with
        if (app.removeClientTag) ran = request.withoutClientTag();
        result = await _run(ran, app, userSigner);
      } catch (e) {
        error = 'Error executing command: $e';
      }
    }

    await _respond(
      app: app,
      bunkerPubkey: request.bunkerPubkey,
      requestId: request.id,
      useNip44: request.useNip44,
      result: result,
      error: error,
    );
    if (error != null) return;

    if (request.command == Nip46Commands.logout) {
      // NIP-46 acks a logout before the session goes
      removeApp(app);
    } else if (request.command == Nip46Commands.switchRelays &&
        app.previousRelays.isNotEmpty) {
      // the app is now on the relays it was answered, whatever changed since
      _editApp(
        app,
        (current) => current._withPreviousRelays(
          _relaysLeft(app.relays, current.relays),
        ),
      );
    }
    _emit(_processedRequestsController, (request: ran, decision: decision));
  }

  /// Answers [request], typically a pending one, with [error] instead of
  /// running it.
  Future<void> rejectRequest(
    Nip46Request request, {
    required RequestDecision decision,
    String error = 'Request rejected',
  }) async {
    final app = getApp(request);
    if (app == null) return;

    _emit(_blockedRequestsController, (request: request, decision: decision));
    await _respond(
      app: app,
      bunkerPubkey: request.bunkerPubkey,
      requestId: request.id,
      useNip44: request.useNip44,
      error: error,
    );
  }

  /// The text the decryption [request] gives the app, without answering it.
  /// Null for another command, or when the key of the account is in a signer
  /// of [addSigner], which may ask the user for it. Throws when the key cannot
  /// decrypt the text.
  Future<String?> previewDecryption(Nip46Request request) async {
    if (request.command != Nip46Commands.nip04Decrypt &&
        request.command != Nip46Commands.nip44Decrypt) {
      return null;
    }
    final app = getApp(request);
    if (app == null || _externalSigners.contains(app.userPubkey)) return null;
    final userSigner = _signers[app.userPubkey];
    if (userSigner == null) return null;
    return _run(request, app, userSigner);
  }

  /// The text the account [pubkey] encrypted for itself in [ciphertext], such
  /// as the private items of a NIP-51 list. Null when the key of the account
  /// is in a signer of [addSigner], which may ask the user for it, or is not
  /// in the bunker. Throws when the key cannot decrypt the text.
  Future<String?> decryptForSelf(String pubkey, String ciphertext) async {
    final signer = _signers[pubkey];
    if (signer == null || _externalSigners.contains(pubkey)) return null;
    // a NIP-04 ciphertext ends with ?iv=, a NIP-44 one is plain base64
    if (ciphertext.contains('?iv=')) {
      // ignore: deprecated_member_use
      return signer.decryptNip04(ciphertext: ciphertext, senderPubkey: pubkey);
    }
    return signer.decryptNip44(ciphertext: ciphertext, senderPubkey: pubkey);
  }

  Future<String> _run(
    Nip46Request request,
    App app,
    NostrSigner userSigner,
  ) async {
    final params = request.params;

    switch (request.command) {
      case Nip46Commands.connect || Nip46Commands.logout:
        return 'ack';
      case Nip46Commands.ping:
        return 'pong';
      case Nip46Commands.switchRelays:
        // a list even when nothing changed, where NIP-46 allows null, keeps the result a string
        return jsonEncode(app.relays);
      case Nip46Commands.getPublicKey:
        return userSigner.publicKey;
      case Nip46Commands.signEvent:
        return _signEvent(params.first, userSigner);
      case Nip46Commands.nip04Encrypt:
        // ignore: deprecated_member_use
        return userSigner.encryptNip04(
          plaintext: params[1],
          recipientPubkey: params[0],
        );
      case Nip46Commands.nip04Decrypt:
        // ignore: deprecated_member_use
        return userSigner.decryptNip04(
          ciphertext: params[1],
          senderPubkey: params[0],
        );
      case Nip46Commands.nip44Encrypt:
        return userSigner.encryptNip44(
          plaintext: params[1],
          recipientPubkey: params[0],
        );
      case Nip46Commands.nip44Decrypt:
        return userSigner.decryptNip44(
          ciphertext: params[1],
          senderPubkey: params[0],
        );
    }
  }

  Future<String> _signEvent(String json, NostrSigner userSigner) async {
    final event = eventToSign(json, pubkey: userSigner.publicKey);
    final signedEvent = await userSigner.sign(event);
    return jsonEncode(signedEvent.toJson());
  }

  Future<void> _respond({
    required App app,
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
        recipientPubkey: app.appPubkey,
      );
    } else {
      // ignore: deprecated_member_use
      content = await bunkerSigner.encryptNip04(
        plaintext: response,
        recipientPubkey: app.appPubkey,
      );
    }

    final responseEvent = await bunkerSigner.sign(
      Nip01Event(
        pubkey: bunkerPubkey,
        kind: 24133,
        tags: [
          ["p", app.appPubkey],
        ],
        content: content,
      ),
    );

    if (_disposed) return;
    // Not awaited: the slowest relay would hold the request pending up to the publish timeout.
    _relayPublishes.publish(responseEvent, relays: _appRelays(app));
  }

  /// Adds the app of [nostrConnect] to [apps] and sends it the connect
  /// response. The app gets [rules] and those of every new app, such as
  /// `ping`: show the [NostrConnectUrl.requestedPermissions] to the user and
  /// pass the accepted ones, see [Rule.fromPermission]. Its requests are
  /// answered while the bunker is started.
  Future<App> connectApp({
    required String userPubkey,
    required NostrConnectUrl nostrConnect,
    List<Rule> rules = const [],
    String? appName,
    bool enableApp = false,
  }) async {
    _checkAccount(userPubkey);

    final bunkerSigner = _keepPrivateKey(
      _signerFactory.generateKeyPair().privateKey,
    );

    final app = App(
      appPubkey: nostrConnect.clientPubkey,
      bunkerPubkey: bunkerSigner.publicKey,
      userPubkey: userPubkey,
      relays: nostrConnect.relays,
      rules: rules,
      name: appName ?? nostrConnect.name,
      url: nostrConnect.url,
      image: nostrConnect.image,
      isEnabled: enableApp,
    ).withMissingRules(_newAppRules);
    _apps.add(app);
    _awaitingPublicKey.add(app.bunkerPubkey);
    // Opened before the connect response, so the first request of the app is not missed
    _refreshSigningRequests();
    _changed();

    await _respond(
      app: app,
      bunkerPubkey: app.bunkerPubkey,
      requestId: generateSecret(),
      useNip44: true,
      result: nostrConnect.secret,
    );

    return app;
  }

  /// Returns a bunker url for [userPubkey]. The first app that connects with
  /// it is added to [apps] and given to [onConnected]. Until then, the url can
  /// be revoked with [cancelBunkerUrl]. The requests of the app are answered
  /// while the bunker is started.
  String getBunkerUrl({
    required String userPubkey,
    String? appName,
    bool enableApp = false,
    void Function(App app)? onConnected,
  }) {
    _checkAccount(userPubkey);

    final bunkerPrivateKey = _signerFactory.generateKeyPair().privateKey;
    final bunkerSigner = _createSigner(bunkerPrivateKey);
    final bunkerPubkey = bunkerSigner.publicKey;

    final bunkerUrl = BunkerUrl(
      pubkey: bunkerPubkey,
      relays: [...defaultBunkerRelays],
    );
    final url = bunkerUrl.url;

    final req = _relayReqs.req(
      relays: {
        for (final relay in _relayUrls(bunkerUrl.relays))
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

      final metadata = connectClientMetadata(message.params);
      final app = App(
        appPubkey: message.appPubkey,
        bunkerPubkey: bunkerPubkey,
        userPubkey: userPubkey,
        name: appName ?? metadata.name,
        url: metadata.url,
        image: metadata.image,
        relays: bunkerUrl.relays,
        rules: _newAppRules,
        isEnabled: enableApp,
      );
      _privateKeys[bunkerPubkey] = bunkerPrivateKey;
      _apps.add(app);
      _awaitingPublicKey.add(bunkerPubkey);
      _refreshSigningRequests();
      _changed();

      _respond(
        app: app,
        bunkerPubkey: bunkerPubkey,
        requestId: message.id,
        useNip44: message.useNip44,
        result: 'ack',
      ).ignore();

      // Not after the response, which can wait for a slow relay until it times out
      onConnected?.call(app);
    });

    return url;
  }

  /// Revokes [bunkerUrl], a url of [getBunkerUrl] that no app used yet.
  void cancelBunkerUrl(String bunkerUrl) {
    final pending = _pendingBunkerUrls.remove(bunkerUrl);
    if (pending == null) return;

    unawaited(pending.req.close());
    _forgetKey(pending.bunkerPubkey);
  }

  App? getApp(Nip46Request request) =>
      _findApp(request.appPubkey, request.bunkerPubkey);

  /// The app of [App.id].
  App? appWithId(String id) => _apps.where((app) => app.id == id).firstOrNull;

  App? _findApp(String appPubkey, String bunkerPubkey) =>
      appOf(_apps, appPubkey, bunkerPubkey);

  void _checkAccount(String userPubkey) {
    if (!_privateKeys.containsKey(userPubkey) &&
        !_externalSigners.contains(userPubkey)) {
      throw ArgumentError.value(
        userPubkey,
        'userPubkey',
        'no key for this account',
      );
    }
  }

  void _emit<T>(StreamController<T> controller, T value) {
    if (!controller.isClosed) controller.add(value);
  }

  void _changed() {
    _scheduleExpiry();
    _emit<void>(_changesController, null);
  }

  /// Closes the REQs of the bunker and disposes the signers it created. Await
  /// it before disposing the [RelayManager].
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _expiryTimer?.cancel();

    _receivedRequestsController.close();
    _pendingRequestsController.close();
    _blockedRequestsController.close();
    _processedRequestsController.close();
    _changesController.close();

    final pendingUrls = [..._pendingBunkerUrls.values];
    _pendingBunkerUrls.clear();
    await Future.wait([
      stop(),
      for (final pending in pendingUrls) pending.req.close(),
    ]);

    await Future.wait([
      for (final MapEntry(key: pubkey, value: signer) in _signers.entries)
        if (!_externalSigners.contains(pubkey)) signer.dispose(),
    ]);
  }
}

extension on App {
  App _withPreviousRelays(List<String> previousRelays) => App(
    appPubkey: appPubkey,
    bunkerPubkey: bunkerPubkey,
    userPubkey: userPubkey,
    name: name,
    url: url,
    image: image,
    relays: relays,
    previousRelays: previousRelays,
    rules: rules,
    isEnabled: isEnabled,
    removeClientTag: removeClientTag,
    listenOnUserPubkey: listenOnUserPubkey,
  );
}
