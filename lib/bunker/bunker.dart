import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:dostr_core/dostr_core.dart';
import 'package:peridot/bunker/app.dart';
import 'package:peridot/bunker/app_connection.dart';
import 'package:peridot/bunker/app_request.dart';
import 'package:peridot/bunker/bunker_url.dart';
import 'package:peridot/bunker/decision.dart';
import 'package:peridot/bunker/nip46_transport.dart';
import 'package:peridot/bunker/nip55_transport.dart';
import 'package:peridot/bunker/nostr_connect_url.dart';
import 'package:peridot/bunker/rule.dart';

export 'package:peridot/bunker/app.dart';
export 'package:peridot/bunker/app_connection.dart';
export 'package:peridot/bunker/app_request.dart';
export 'package:peridot/bunker/bunker_url.dart';
export 'package:peridot/bunker/decision.dart';
export 'package:peridot/bunker/nip55_transport.dart';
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
  final LocalSignerFactory _signerFactory;
  final DateTime Function() _clock;
  final List<App> _apps = [];
  final List<String> defaultBunkerRelays = [];

  /// The connected apps. Add, edit and remove them with the methods of the
  /// bunker, such as [addApp], [updateApp] and [removeApp].
  late final List<App> apps = UnmodifiableListView(_apps);

  late final Nip46Transport _nip46;

  /// Takes the requests of the apps of [connectAndroidApp].
  late final Nip55Transport nip55;

  // the id of the connected apps that get the user pubkey once, even before being enabled, so their login completes
  final Set<String> _awaitingPublicKey = {};

  // the requests of the apps being added, by id: they wait for the user to enable the app, rather than get the error of a disabled app
  final Map<String, List<AppRequest>> _awaitingEnabling = {};

  bool _disposed = false;

  /// When the rules with a quota allowed a request, by [App.id]. Each rule
  /// gets the uses of its conditions, see [ruleUses].
  final Map<String, List<({Rule rule, List<DateTime> times})>> _ruleUses = {};

  /// Ends the rules that expire, see [_endExpiredRules].
  Timer? _expiryTimer;

  // a browser fires a timeout beyond 24.8 days at once
  static const _maxTimerDelay = Duration(days: 1);

  final _receivedRequestsController = StreamController<AppRequest>.broadcast();
  final _pendingRequestsController = StreamController<AppRequest>.broadcast();
  final _blockedRequestsController =
      StreamController<AnsweredRequest>.broadcast();
  final _processedRequestsController =
      StreamController<AnsweredRequest>.broadcast();
  final _failedRequestsController = StreamController<FailedRequest>.broadcast();
  final _abandonedRequestsController = StreamController<AppRequest>.broadcast();
  final _changesController = StreamController<void>.broadcast();

  /// Each request of an app as it comes, before its app decides it.
  Stream<AppRequest> get receivedRequestsStream =>
      _receivedRequestsController.stream;

  /// Trigger on new unprocessed request, to run with [processRequest] or to
  /// refuse with [rejectRequest]
  Stream<AppRequest> get pendingRequestsStream =>
      _pendingRequestsController.stream;

  /// Trigger on a refused request, as it is answered with an error
  Stream<AnsweredRequest> get blockedRequestsStream =>
      _blockedRequestsController.stream;

  /// Trigger on new processed request
  Stream<AnsweredRequest> get processedRequestsStream =>
      _processedRequestsController.stream;

  /// Trigger on an allowed request that could not run, as it is answered with
  /// an error
  Stream<FailedRequest> get failedRequestsStream =>
      _failedRequestsController.stream;

  /// Trigger on a request that can no longer get an answer, since its Android
  /// app stopped waiting.
  Stream<AppRequest> get abandonedRequestsStream =>
      _abandonedRequestsController.stream;

  /// Trigger when [apps] or [privateKeys] changed, so they can be saved.
  Stream<void> get changes => _changesController.stream;

  /// pubkey -> private key, of the accounts and of the connected apps
  final Map<String, String> _privateKeys = {};

  final Map<String, NostrSigner> _signers = {};

  /// The accounts of [addSigner], whose signers belong to the caller
  final Set<String> _externalSigners = {};

  /// The keys to save: the accounts and the keys of the connected apps.
  List<String> get privateKeys => _privateKeys.values.toList();

  bool get isStarted => _nip46.isStarted;

  Bunker({
    required RelayReqs relayReqs,
    required RelayPublishes relayPublishes,
    required this._signerFactory,
    Duration relayRetryDelay = const Duration(minutes: 1),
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
    _nip46 = Nip46Transport(
      relayReqs: relayReqs,
      relayPublishes: relayPublishes,
      relayRetryDelay: relayRetryDelay,
      apps: this.apps,
      signers: UnmodifiableMapView(_signers),
      onRequest: _receive,
    );
    nip55 = Nip55Transport(
      apps: this.apps,
      onRequest: _receive,
      onSilentRequest: _receiveSilently,
      onAbandoned: _abandon,
    );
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

  /// The signer that [addSigner] gave for [pubkey].
  NostrSigner? signerOf(String pubkey) =>
      _externalSigners.contains(pubkey) ? _signers[pubkey] : null;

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
      throw ArgumentError.value(app.id, 'app', 'already added, see updateApp');
    }
    _apps.add(app);
    _nip46.refresh();
    _changed();
  }

  /// Adds [privateKeys] and [apps], such as those of a backup, as
  /// [addPrivateKey] and [addApp] do, but in one change.
  void addAll({
    required Iterable<String> privateKeys,
    required Iterable<App> apps,
  }) {
    for (final app in apps) {
      if (_indexOf(app) != -1) {
        throw ArgumentError.value(app.id, 'apps', 'already added');
      }
    }
    privateKeys.forEach(_keepPrivateKey);
    _apps.addAll(apps);
    _nip46.refresh();
    _changed();
  }

  /// Replaces the app that has the [App.id] of [app], such as
  /// `bunker.updateApp(app.copyWith(name: 'Renamed'))`. Resubscribes if what
  /// the app is listened to on changed, and emits [changes].
  ///
  /// The relays it leaves go to [Nip46Connection.previousRelays], until the
  /// app sends `switch_relays` and gets the new ones.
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
      (current) => switch ((current.connection, app.connection)) {
        (final Nip46Connection from, final Nip46Connection to) => app.copyWith(
          connection: to.replacing(from),
        ),
        _ => app,
      },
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
    _awaitingPublicKey.remove(app.id);
    _awaitingEnabling.remove(app.id);
    _ruleUses.remove(app.id);

    if (app.connection case Nip46Connection(:final bunkerPubkey)
        when bunkerPubkey != app.userPubkey && !_isKeyUsed(bunkerPubkey)) {
      _forgetKey(bunkerPubkey);
    }

    _nip46.refresh();
    nip55.refresh();
    _changed();
  }

  bool _isKeyUsed(String pubkey) => _apps.any(
    (app) =>
        app.userPubkey == pubkey ||
        switch (app.connection) {
          Nip46Connection(:final bunkerPubkey) => bunkerPubkey == pubkey,
          Nip55Connection() => false,
        },
  );

  int _indexOf(App app) => _apps.indexWhere((e) => e.id == app.id);

  void _editApp(App app, App Function(App current) edit) {
    final index = _indexOf(app);
    if (index == -1) return;

    final edited = _apps[index] = edit(_apps[index]);
    _nip46.refresh();
    _changed();
    if (edited.isEnabled) _answerAwaitingEnabling(edited);
  }

  void _answerAwaitingEnabling(App app) {
    for (final request in _awaitingEnabling.remove(app.id) ?? const []) {
      unawaited(_answerOrWait(request, app));
    }
  }

  /// Listens to the requests of [apps], or listens again if already started.
  void start() => _nip46.start();

  /// Stops answering the requests of [apps], until [start].
  Future<void> stop() => _nip46.stop();

  Future<void> _receive(AppRequest request, App app) async {
    _emit(_receivedRequestsController, request);

    if (_skipsPermissions(request, app)) {
      await processRequest(
        request,
        decision: RequestDecision.noPermissionNeeded,
      );
      return;
    }

    if (_awaitingEnabling[app.id] case final waiting? when !app.isEnabled) {
      waiting.add(request);
      return;
    }
    await _answerOrWait(request, app);
  }

  Future<void> _answerOrWait(AppRequest request, App app) async {
    if (!await _answerAsDecided(request, app)) {
      _emit(_pendingRequestsController, request);
    }
  }

  /// Answers [request] if the settings of [app] decide it, without bothering
  /// the user: not even for a signer of [addSigner], which may ask them.
  /// Returns whether it did.
  Future<bool> _receiveSilently(AppRequest request, App app) async {
    final decided = _decide(request, app);
    if (decided == null) return false;
    if (decided.isAllowed && _externalSigners.contains(app.userPubkey)) {
      return false;
    }
    _emit(_receivedRequestsController, request);
    return _answerAsDecided(request, app);
  }

  void _abandon(AppRequest request) =>
      _emit(_abandonedRequestsController, request);

  /// Answers [request], a pending one, if the settings of its app decide it
  /// now, such as with a rule given since. Returns whether they did.
  Future<bool> answerAsDecided(AppRequest request) async {
    final app = getApp(request);
    // a disabled app refuses everything: its pending requests wait for it
    if (app == null || !app.isEnabled) return false;
    return _answerAsDecided(request, app);
  }

  /// The answer the settings of the app of [request] give it now, without
  /// answering it, as [App.decide]. Null also when the rule that would allow
  /// it reached its quota.
  ({bool isAllowed, RequestDecision decision})? decide(AppRequest request) {
    final app = getApp(request);
    return app == null ? null : _decide(request, app);
  }

  ({bool isAllowed, RequestDecision decision})? _decide(
    AppRequest request,
    App app,
  ) {
    final decided = app.decide(request, time: _clock());
    if (decided case (isAllowed: true, decision: RequestDecision(:final rule?))
        when reachedQuota(app, rule)) {
      return null;
    }
    return decided;
  }

  Future<bool> _answerAsDecided(AppRequest request, App app) async {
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
          final since = _quotaStart(rule.quota!);
          _usesOf(app, rule)
            ..removeWhere((time) => !time.isAfter(since))
            ..add(_clock());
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
    final since = _quotaStart(quota);
    // Forgets none: the user may only be trying a shorter period for the rule
    return _usesOf(app, rule).where((time) => time.isAfter(since)).length;
  }

  DateTime _quotaStart(RuleQuota quota) =>
      _clock().subtract(quota.period.duration);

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

  bool _skipsPermissions(AppRequest request, App app) =>
      switch (request.command) {
        // they only touch the session of the app, never the account
        Nip46Commands.switchRelays || Nip46Commands.logout => true,
        Nip46Commands.getPublicKey => _awaitingPublicKey.remove(app.id),
        _ => false,
      };

  /// Runs [request], typically a pending one the user accepted, and answers
  /// the app. The processed request it emits holds what was run, such as the
  /// event signed without its client tag.
  Future<void> processRequest(
    AppRequest request, {
    required RequestDecision decision,
  }) async {
    final app = getApp(request);
    if (app == null) return;
    // signs nothing that nobody gets
    if (request.origin is Nip55Origin && !nip55.isWaiting(request)) return;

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

    await _respond(request, app, result: result, error: error);
    if (error != null) {
      _emit(_failedRequestsController, (
        request: request,
        decision: decision,
        error: error,
      ));
      return;
    }

    if (request.command == Nip46Commands.logout) {
      // NIP-46 acks a logout before the session goes
      removeApp(app);
    } else if (request.command == Nip46Commands.switchRelays) {
      _endRelaySwitch(app);
    }
    _emit(_processedRequestsController, (request: ran, decision: decision));
  }

  Future<void> _respond(
    AppRequest request,
    App app, {
    String? result,
    String? error,
  }) async {
    switch (request.origin) {
      case final Nip46Origin origin:
        if (app.connection case final Nip46Connection connection) {
          await _nip46.respond(
            request.id,
            origin,
            connection,
            result: result,
            error: error,
          );
        }
      case Nip55Origin():
        nip55.respond(request, result: result);
    }
  }

  /// [answered], as it was when its `switch_relays` got its relays, is now on
  /// them, whatever changed since.
  void _endRelaySwitch(App answered) {
    if (answered.connection
        case Nip46Connection(:final relays, :final previousRelays)
        when previousRelays.isNotEmpty) {
      _editApp(
        answered,
        (current) => switch (current.connection) {
          final Nip46Connection connection => current.copyWith(
            connection: connection.withAppMovedTo(relays),
          ),
          Nip55Connection() => current,
        },
      );
    }
  }

  /// Answers [request], typically a pending one, with [error] instead of
  /// running it.
  Future<void> rejectRequest(
    AppRequest request, {
    required RequestDecision decision,
    String error = 'Request rejected',
  }) async {
    final app = getApp(request);
    if (app == null) return;

    _emit(_blockedRequestsController, (request: request, decision: decision));
    await _respond(request, app, error: error);
  }

  /// The text the decryption [request] gives the app, without answering it.
  /// Null for another command, or when the key of the account is in a signer
  /// of [addSigner], which may ask the user for it. Throws when the key cannot
  /// decrypt the text.
  Future<String?> previewDecryption(AppRequest request) async {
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
    AppRequest request,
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
        return jsonEncode(switch (app.connection) {
          Nip46Connection(:final relays) => relays,
          Nip55Connection() => const <String>[],
        });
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

  /// Adds the app of [nostrConnect] to [apps] and sends it the connect
  /// response. The app gets [rules] and those of every new app, such as
  /// `ping`: show the [NostrConnectUrl.requestedPermissions] to the user and
  /// pass the accepted ones, see [Rule.fromPermission]. Its requests are
  /// answered while the bunker is started. Until the app is enabled, they
  /// wait, except those that need no permission, such as its first
  /// `get_public_key`.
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

    final connection = Nip46Connection(
      appPubkey: nostrConnect.clientPubkey,
      bunkerPubkey: bunkerSigner.publicKey,
      relays: nostrConnect.relays,
    );
    final app = App(
      connection: connection,
      userPubkey: userPubkey,
      rules: rules,
      name: appName ?? nostrConnect.name,
      url: nostrConnect.url,
      image: nostrConnect.image,
      isEnabled: enableApp,
    ).withMissingRules(_newAppRules);
    _apps.add(app);
    _awaitingPublicKey.add(app.id);
    if (!enableApp) _awaitingEnabling[app.id] = [];
    // Opened before the connect response, so the first request of the app is not missed
    _nip46.refresh();
    _changed();

    await _nip46.sendConnectSecret(connection, nostrConnect.secret);

    return app;
  }

  /// Connects the Android app of [connection] to the account [userPubkey],
  /// enabled, with [rules], such as the [nip55Permissions] the user accepted.
  /// An app that logs in again keeps its name and its other rules.
  App connectAndroidApp({
    required Nip55Connection connection,
    required String userPubkey,
    String? name,
    List<Rule> rules = const [],
  }) {
    _checkAccount(userPubkey);

    App connect(App app) => rules
        .fold(app, (app, rule) => app.copyWith(rules: app.rulesWith(rule)))
        .copyWith(isEnabled: true);

    final app = App(connection: connection, userPubkey: userPubkey, name: name);
    if (_indexOf(app) == -1) {
      addApp(connect(app));
    } else {
      _editApp(app, connect);
    }
    return appWithId(app.id)!;
  }

  /// Returns a bunker url for [userPubkey]. The first app that connects with
  /// it is added to [apps] and given to [onConnected]. Until then, the url can
  /// be revoked with [cancelBunkerUrl]. The requests of the app are answered
  /// while the bunker is started. Until the app is enabled, they wait,
  /// except those that need no permission, such as its first
  /// `get_public_key`. The permissions the app asks for in its `connect`
  /// become rules with [requestedRule], and are ignored without it.
  String getBunkerUrl({
    required String userPubkey,
    String? appName,
    bool enableApp = false,
    Rule Function(String permission)? requestedRule,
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
    _nip46.awaitApp(
      bunkerUrl,
      bunkerSigner: bunkerSigner,
      addApp: (connection, metadata, requestedPermissions) {
        final app = App(
          connection: connection,
          userPubkey: userPubkey,
          name: appName ?? metadata.name,
          url: metadata.url,
          image: metadata.image,
          rules: [
            if (requestedRule != null)
              ...requestedPermissions.map(requestedRule),
          ],
          isEnabled: enableApp,
        ).withMissingRules(_newAppRules);
        _privateKeys[bunkerPubkey] = bunkerPrivateKey;
        _apps.add(app);
        _awaitingPublicKey.add(app.id);
        if (!enableApp) _awaitingEnabling[app.id] = [];
        _nip46.refresh();
        _changed();
        return app;
      },
      onConnected: onConnected,
    );

    return bunkerUrl.url;
  }

  /// Revokes [bunkerUrl], a url of [getBunkerUrl] that no app used yet.
  void cancelBunkerUrl(String bunkerUrl) {
    final bunkerPubkey = _nip46.cancelBunkerUrl(bunkerUrl);
    if (bunkerPubkey != null) _forgetKey(bunkerPubkey);
  }

  App? getApp(AppRequest request) => appWithId(request.appId);

  /// The app of [App.id].
  App? appWithId(String id) => _apps.where((app) => app.id == id).firstOrNull;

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
    _failedRequestsController.close();
    _abandonedRequestsController.close();
    _changesController.close();

    nip55.dispose();
    await _nip46.dispose();

    await Future.wait([
      for (final MapEntry(key: pubkey, value: signer) in _signers.entries)
        if (!_externalSigners.contains(pubkey)) signer.dispose(),
    ]);
  }
}
