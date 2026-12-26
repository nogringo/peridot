import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:dostr_nip07/dostr_nip07.dart';
import 'package:dostr_nip46/dostr_nip46.dart' show Nip46Signer;
import 'package:dostr_nip55/dostr_nip55.dart';
import 'package:flutter/foundation.dart' show kIsWeb, setEquals;
import 'package:flutter/widgets.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/config.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/event_lookup.dart';
import 'package:peridot/controllers/replaced_versions.dart';
import 'package:peridot/controllers/request_log.dart';
import 'package:peridot/models/backup.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/models/signer_account.dart';
import 'package:peridot/services/remote_signers.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/open_app_storage.dart';
import 'package:peridot/storage/secure_storage.dart';
import 'package:peridot/storage/setting_keys.dart';
import 'package:peridot/utils/app_image.dart' as app_image;

// TODO add an option on the settings page to remove the client tag for new apps
// TODO be able to edit the json
// TODO show a diferent request screeen for know kinds like 0, 5
// TODO protect private keys on web: secure storage keeps its raw AES key in localStorage next to the ciphertext, so any script on the origin or anyone with the browser profile can decrypt them

class Repository extends Controller {
  final Bunker bunker;
  final MetadataFetcher metadataFetcher;
  final RemoteSigners remoteSigners;

  /// Gives the version a replaceable event to sign replaces, see
  /// [freshEventLookup].
  final CurrentEventLookup lookUpCurrentEvent;

  /// Fetches the picture of an app, see [appImages].
  final Future<Uint8List?> Function(String url) downloadAppImage;

  Repository({
    required this.bunker,
    required this.metadataFetcher,
    required this.lookUpCurrentEvent,
    required this.remoteSigners,
    this.downloadAppImage = app_image.downloadAppImage,
  });

  /// The repository the [RepositoryScope] above [context] gives.
  static Repository of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<RepositoryScope>()!.repository;

  bool isAppLoaded = false;
  Set<String> usersPubkeys = {};

  /// When each app last got an answer, by [App.id].
  Map<String, int> appLastUsed = {};

  /// The accounts of [usersPubkeys] whose key stays in a signer, by pubkey.
  final Map<String, SignerAccount> signerAccounts = {};

  /// The names the user gave to accounts of [usersPubkeys], by pubkey. Peridot
  /// shows them in place of the ones of the profiles, and never publishes them.
  final Map<String, String> accountNames = {};

  /// The pictures of the apps, by [App.id], fetched once from [App.image]
  /// and kept in [storage]. See [syncAppImages].
  final Map<String, Uint8List> appImages = {};

  // Once a launch, so that a picture that cannot be fetched is not asked for at every change
  final _triedAppImages = <String>{};

  StreamSubscription<void>? bunkerChangesSub;
  StreamSubscription<AppRequest>? receivedRequestsSub;
  StreamSubscription<AppRequest>? pendingRequestsSub;
  StreamSubscription<AnsweredRequest>? blockedRequestsSub;
  StreamSubscription<AnsweredRequest>? processedRequestsSub;
  StreamSubscription<FailedRequest>? failedRequestsSub;
  StreamSubscription<AppRequest>? abandonedRequestsSub;

  final _newPendingRequests = StreamController<BunkerRequest>.broadcast();

  /// The requests that start to wait for the user, once in [requestLog].
  Stream<BunkerRequest> get newPendingRequests => _newPendingRequests.stream;

  late AppStorage storage;
  late RequestLog requestLog;
  late ReplacedVersions _replacedVersions;

  /// Restores everything. The apps over relays wait for [Bunker.start].
  Future<void> loadApp() async {
    if (isAppLoaded) return;
    isAppLoaded = true;

    await loadPrivateKeys();
    await loadSignerAccounts();
    await open(await openAppStorage());
    update();
    listenToBunker();
  }

  /// Logs the requests of the bunker and saves its changes.
  @visibleForTesting
  void listenToBunker() {
    // The bunker also edits its apps itself, on a connect, logout or switch_relays.
    bunkerChangesSub = bunker.changes.listen((_) {
      update();
      saveBunkerState();
      syncAppImages();
    });
    unawaited(syncAppImages());

    receivedRequestsSub = bunker.receivedRequestsStream.listen(
      (request) => _replacedVersions.received(request).ignore(),
    );

    pendingRequestsSub = bunker.pendingRequestsStream.listen((req) async {
      final pending = BunkerRequest(
        originalRequest: req,
        status: BunkerRequestStatus.pending,
      );
      final logged = requestLog.put(pending);
      update();
      await logged;
      _replacedVersions.logged(pending.key);
      _newPendingRequests.add(pending);
    });

    blockedRequestsSub = bunker.blockedRequestsStream.listen((answered) async {
      await requestLog.putAnswer(answered, BunkerRequestStatus.blocked);
      _replacedVersions.logged(answered.request.key);
    });

    failedRequestsSub = bunker.failedRequestsStream.listen((failed) async {
      final (:request, :decision, :error) = failed;
      await requestLog.putAnswer(
        (request: request, decision: decision),
        BunkerRequestStatus.failed,
        error: error,
      );
      _replacedVersions.logged(request.key);
    });

    abandonedRequestsSub = bunker.abandonedRequestsStream.listen(
      (request) => requestLog.delete([request.key]),
    );

    processedRequestsSub = bunker.processedRequestsStream.listen((
      answered,
    ) async {
      // gone once it logged out
      final app = bunker.getApp(answered.request);
      await requestLog.putAnswer(
        answered,
        BunkerRequestStatus.processed,
        userPubkey: app?.userPubkey,
      );
      _replacedVersions.logged(answered.request.key);
      if (app == null) return;

      appLastUsed[app.id] = DateTime.now().millisecondsSinceEpoch;
      await saveAppLastUsed();
    });
  }

  /// Restores the apps and settings kept in [storage], which gets every
  /// change from now on.
  Future<void> open(AppStorage storage) async {
    this.storage = storage;
    requestLog = RequestLog(storage);
    _replacedVersions = ReplacedVersions(
      bunker,
      requestLog,
      lookUpCurrentEvent,
    );
    final settings = await storage.readSettings();

    if (settings[SettingKeys.apps] case final List apps) {
      for (final app in apps) {
        bunker.addApp(App.fromJson(app as Map<String, dynamic>));
      }
    }
    appImages.addAll(await storage.readAppImages());
    if (settings[SettingKeys.defaultBunkerRelays] case final List relays) {
      bunker.defaultBunkerRelays
        ..clear()
        ..addAll(List<String>.from(relays));
    }
    if (settings[SettingKeys.usersPubkeys] case final List pubkeys) {
      usersPubkeys.addAll(List<String>.from(pubkeys));
    }
    if (settings[SettingKeys.accountNames] case final Map names) {
      accountNames.addAll(Map<String, String>.from(names));
    }
    if (settings[SettingKeys.appLastUsed] case final Map lastUsed) {
      appLastUsed = {
        for (final app in bunker.apps)
          if ((lastUsed[app.id] ?? lastUsed[_idBeforeAppIds(app)])
              case final int time)
            app.id: time,
      };
    }
    await _restoreRuleUses();
    await _forgetAbandonedRequests();
  }

  /// Deletes the pending requests of the Android apps, which stopped waiting
  /// when Peridot did.
  Future<void> _forgetAbandonedRequests() => Future.wait([
    for (final app in bunker.apps)
      if (app.connection is Nip55Connection)
        requestLog.deleteWhere(
          RequestQuery(appId: app.id, status: BunkerRequestStatus.pending),
        ),
  ]);

  /// What [appLastUsed] was saved by before apps had an id.
  static String? _idBeforeAppIds(App app) => switch (app.connection) {
    Nip46Connection(:final appPubkey) => appPubkey,
    Nip55Connection() => null,
  };

  /// Gives the bunker the requests that the rules with a quota allowed in
  /// their last period, which it forgot when it stopped.
  Future<void> _restoreRuleUses() async {
    final now = DateTime.now();
    for (final app in bunker.apps) {
      for (final rule in app.rules) {
        final quota = rule.quota ?? rule.replaced?.quota;
        if (quota == null) continue;
        final since = now.subtract(quota.period.duration);
        final query = RequestQuery(
          appId: app.id,
          status: BunkerRequestStatus.processed,
          command: _logCommand(rule),
        );

        final uses = <DateTime>[];
        const pageSize = 100;
        for (var offset = 0; ; offset += pageSize) {
          final page = await requestLog.find(
            query,
            offset: offset,
            limit: pageSize,
          );
          for (final request in page) {
            final time = request.answeredAt ?? request.date;
            if (request.decision?.rule case final decided?
                when decided.quota != null &&
                    decided.hasSameConditions(rule) &&
                    time.isAfter(since)) {
              uses.add(time);
            }
          }
          if (page.length < pageSize || page.last.date.isBefore(since)) break;
        }
        bunker.restoreRuleUses(app, rule, uses);
      }
    }
  }

  /// The command the log keeps for the requests [rule] matches, null when
  /// they can have several.
  static String? _logCommand(Rule rule) => switch (rule) {
    Rule(:final method, :final kind?) => '$method:$kind',
    // the log keeps the kind of every sign_event in its command
    Rule(method: 'sign_event') => null,
    Rule(:final method) => method,
  };

  Future<void> addAccount(String privateKey) async {
    final pubkey = Bip340.getPublicKey(privateKey);
    usersPubkeys.add(pubkey);
    bunker.addPrivateKey(privateKey);
    update();
    await saveBunkerState();
  }

  /// Adds the account of [signer], logged in as [account]. Returns false,
  /// without taking [signer], when [usersPubkeys] already has it.
  Future<bool> addSignerAccount(
    SignerAccount account,
    NostrSigner signer,
  ) async {
    if (usersPubkeys.contains(account.pubkey)) return false;

    bunker.addSigner(signer);
    signerAccounts[account.pubkey] = account;
    usersPubkeys.add(account.pubkey);
    update();
    await saveBunkerState();
    unawaited(_followRelays(account));
    return true;
  }

  /// Moves to the relays the remote signers moved to, now and every day.
  void followRemoteSigners() {
    unawaited(switchSignerRelays());
    // not more often: each time adds a line to the log of a signer like Peridot
    Timer.periodic(const Duration(days: 1), (_) => switchSignerRelays());
  }

  @visibleForTesting
  Future<void> switchSignerRelays() =>
      Future.wait(signerAccounts.values.map(_followRelays));

  /// Asks the remote signer of [account], if it has one, which relays to use
  /// from now on, and saves them.
  Future<void> _followRelays(SignerAccount account) async {
    final signer = bunker.signerOf(account.pubkey);
    if (account is! Nip46Account || signer is! Nip46Signer) return;
    try {
      // long, as a signer that answers too late would move without Peridot
      await signer.switchRelays(timeout: const Duration(minutes: 1));
    } on SignerRequestException {
      // offline, or without switch_relays: it stays on the same relays
      return;
    }

    final isRemoved = !identical(signerAccounts[account.pubkey], account);
    final connection = signer.connection;
    if (isRemoved ||
        setEquals(
          connection.relays.toSet(),
          account.connection.relays.toSet(),
        )) {
      return;
    }
    signerAccounts[account.pubkey] = Nip46Account(
      account.pubkey,
      connection: connection,
    );
    await saveBunkerState();
  }

  /// Gives [name] to the account of [pubkey], which goes back to the name of
  /// its profile when [name] is empty. See [accountNames].
  Future<void> renameAccount(String pubkey, String name) async {
    if (!usersPubkeys.contains(pubkey)) return;
    if (name.isEmpty) {
      accountNames.remove(pubkey);
    } else {
      accountNames[pubkey] = name;
    }
    update();
    await saveAccountNames();
  }

  /// The apps that sign with the account of [pubkey].
  List<App> appsOf(String pubkey) =>
      bunker.apps.where((app) => app.userPubkey == pubkey).toList();

  /// Removes the account of [pubkey] and its [appsOf], as [removeApp] does.
  Future<void> removeAccount(String pubkey) async {
    final apps = appsOf(pubkey);
    apps.forEach(bunker.removeApp);
    usersPubkeys.remove(pubkey);
    accountNames.remove(pubkey);
    if (signerAccounts.remove(pubkey) != null) {
      final signer = bunker.removeSigner(pubkey);
      if (signer != null) unawaited(closeSigner(signer));
    } else {
      bunker.removePrivateKey(pubkey);
    }
    update();
    await Future.wait([
      saveBunkerState(),
      saveAccountNames(),
      _forgetApps(apps),
    ]);
  }

  String? privateKeyOf(String pubkey) => bunker.privateKeys
      .where((privateKey) => Bip340.getPublicKey(privateKey) == pubkey)
      .firstOrNull;

  Future<void> removeApp(App app) async {
    bunker.removeApp(app);
    update();

    await Future.wait([
      saveApps(),
      _forgetApps([app]),
    ]);
  }

  /// Deletes the requests and the last use of [apps], once removed.
  Future<void> _forgetApps(List<App> apps) async {
    if (apps.isEmpty) return;
    for (final app in apps) {
      appLastUsed.remove(app.id);
    }
    await Future.wait([
      saveAppLastUsed(),
      for (final app in apps)
        requestLog.deleteWhere(RequestQuery(appId: app.id)),
    ]);
  }

  Backup createBackup() => Backup(
    createdAt: DateTime.now(),
    pubkeys: [...usersPubkeys],
    accountNames: {...accountNames},
    privateKeys: bunker.privateKeys,
    signerAccounts: [...signerAccounts.values],
    apps: [...bunker.apps],
    defaultBunkerRelays: [...bunker.defaultBunkerRelays],
  );

  /// What [restoreBackup] can add from [backup]: without the accounts and the
  /// apps that are already here, which stay as they are, and those that only
  /// work on another system, such as a browser extension. [hasOthers] tells
  /// whether there are some of the latter.
  ({Backup missing, bool hasOthers}) compareBackup(Backup backup) {
    final privateKeys = {
      for (final privateKey in backup.privateKeys)
        Bip340.getPublicKey(privateKey): privateKey,
    };
    final newSigners = {
      for (final account in backup.signerAccounts)
        if (!usersPubkeys.contains(account.pubkey) && _worksHere(account))
          account.pubkey: account,
    };
    final newPubkeys = [
      for (final pubkey in backup.pubkeys)
        if (!usersPubkeys.contains(pubkey) &&
            (newSigners.containsKey(pubkey) || privateKeys.containsKey(pubkey)))
          pubkey,
    ];
    final pubkeys = {...usersPubkeys, ...newPubkeys};

    final otherApps = [
      for (final app in backup.apps)
        if (bunker.appWithId(app.id) == null) app,
    ];
    final newApps = [
      for (final app in otherApps)
        if (pubkeys.contains(app.userPubkey) &&
            (app.connection is Nip46Connection || Nip55SignerApp.isSupported))
          app,
    ];

    final usedKeys = {
      ...newPubkeys,
      for (final app in newApps)
        if (app.connection case Nip46Connection(:final bunkerPubkey))
          bunkerPubkey,
    };
    return (
      missing: Backup(
        createdAt: backup.createdAt,
        pubkeys: newPubkeys,
        accountNames: {
          for (final pubkey in newPubkeys) pubkey: ?backup.accountNames[pubkey],
        },
        privateKeys: [
          for (final pubkey in usedKeys)
            // the key of an account that has a signer here stays out
            if (!newSigners.containsKey(pubkey) &&
                !signerAccounts.containsKey(pubkey))
              ?privateKeys[pubkey],
        ],
        signerAccounts: [...newSigners.values],
        apps: newApps,
        defaultBunkerRelays: backup.defaultBunkerRelays,
      ),
      hasOthers:
          newApps.length < otherApps.length ||
          !pubkeys.containsAll(backup.pubkeys),
    );
  }

  static bool _worksHere(SignerAccount account) => switch (account) {
    Nip07Account() => kIsWeb,
    Nip46Account() => true,
    Nip55Account() => Nip55SignerApp.isSupported,
  };

  /// Adds what [backup] has that is not here, see [compareBackup]. The default
  /// relays only change on a new Peridot, without an account.
  Future<void> restoreBackup(Backup backup) async {
    final (:missing, hasOthers: _) = compareBackup(backup);
    if (usersPubkeys.isEmpty) {
      bunker.defaultBunkerRelays
        ..clear()
        ..addAll(missing.defaultBunkerRelays);
    }
    for (final account in missing.signerAccounts) {
      bunker.addSigner(_restoreSigner(account));
      signerAccounts[account.pubkey] = account;
    }
    usersPubkeys.addAll(missing.pubkeys);
    accountNames.addAll(missing.accountNames);
    bunker.addAll(privateKeys: missing.privateKeys, apps: missing.apps);
    update();
    await Future.wait([saveBunkerState(), saveAccountNames()]);
    missing.signerAccounts.map(_followRelays).forEach(unawaited);
  }

  /// Answers the pending requests of [app] that [rule], given since, matches,
  /// unless a narrower rule leaves them to the user.
  Future<void> answerPendingRequests(App app, Rule rule) async {
    // Read before answering, which moves requests out of the query.
    final matching = await _pendingRequests(app, rule).toList();
    await Future.wait(matching.map(bunker.answerAsDecided));
  }

  /// How many requests [answerPendingRequests] would answer, had [app] been
  /// given [rule], in place of [replacing] for an edited one.
  Future<int> countAnswerable(App app, Rule rule, {Rule? replacing}) async {
    final current = bunker.appWithId(app.id);
    if (current == null || !current.isEnabled) return 0;
    final edited = current.copyWith(
      rules: current.rulesWith(rule, replacing: replacing),
    );

    var count = 0;
    final usesLeft = <Rule, int>{};
    await for (final request in _pendingRequests(edited, rule)) {
      final decided = edited.decide(request);
      if (decided == null) continue;
      if (decided.decision.rule case final deciding? when decided.isAllowed) {
        if (deciding.quota case final quota?) {
          final left = usesLeft[deciding] ??=
              quota.count - bunker.ruleUses(edited, deciding)!;
          if (left <= 0) continue;
          usesLeft[deciding] = left - 1;
        }
      }
      count++;
    }
    return count;
  }

  /// The pending requests of [app] that [rule] matches.
  Stream<AppRequest> _pendingRequests(App app, Rule rule) async* {
    final query = RequestQuery(
      appId: app.id,
      status: BunkerRequestStatus.pending,
      command: _logCommand(rule),
    );

    const pageSize = 100;
    for (var offset = 0; ; offset += pageSize) {
      final page = await requestLog.find(
        query,
        offset: offset,
        limit: pageSize,
      );
      for (final request in page) {
        if (rule.matches(request.originalRequest)) {
          yield request.originalRequest;
        }
      }
      if (page.length < pageSize) break;
    }
  }

  /// Fetches the pictures of the apps that have none yet, and forgets those of
  /// the apps that are gone.
  Future<void> syncAppImages() async {
    final appIds = {for (final app in bunker.apps) app.id};
    final gone = [
      for (final appId in appImages.keys)
        if (!appIds.contains(appId)) appId,
    ];
    gone.forEach(appImages.remove);

    await Future.wait([
      if (gone.isNotEmpty) storage.deleteAppImages(gone),
      for (final app in bunker.apps)
        if (app.image case final url?
            when !appImages.containsKey(app.id) && _triedAppImages.add(app.id))
          _fetchAppImage(app.id, url),
    ]);
  }

  Future<void> _fetchAppImage(String appId, String url) async {
    final image = await downloadAppImage(url);
    if (image != null) await setAppImage(appId, image);
  }

  /// Keeps [image] as the picture of the app with [appId], unless it is gone.
  Future<void> setAppImage(String appId, Uint8List image) async {
    if (bunker.appWithId(appId) == null) return;

    appImages[appId] = image;
    update();
    await storage.putAppImage(appId, image);
  }

  Future<void> saveApps() =>
      storage.writeSettings({SettingKeys.apps: _appsJson()});

  Future<void> saveAccountNames() =>
      storage.writeSettings({SettingKeys.accountNames: accountNames});

  Future<void> saveAppLastUsed() =>
      storage.writeSettings({SettingKeys.appLastUsed: appLastUsed});

  Future<void> saveBunkerState() async {
    await Future.wait([
      secureStorage.write(
        key: StorageKeys.privateKeys,
        value: jsonEncode(bunker.privateKeys),
      ),
      secureStorage.write(
        key: StorageKeys.signerAccounts,
        value: jsonEncode([
          for (final account in signerAccounts.values) account.toJson(),
        ]),
      ),
      storage.writeSettings({
        SettingKeys.apps: _appsJson(),
        SettingKeys.defaultBunkerRelays: bunker.defaultBunkerRelays,
        SettingKeys.usersPubkeys: usersPubkeys.toList(),
      }),
    ]);
  }

  Future<void> loadPrivateKeys() async {
    final storedPrivateKeys = await secureStorage.read(
      key: StorageKeys.privateKeys,
    );
    if (storedPrivateKeys == null) return;
    for (final privateKey in List<String>.from(jsonDecode(storedPrivateKeys))) {
      bunker.addPrivateKey(privateKey);
    }
  }

  Future<void> loadSignerAccounts() async {
    final stored = await secureStorage.read(key: StorageKeys.signerAccounts);
    if (stored == null) return;
    for (final json in jsonDecode(stored) as List) {
      final account = SignerAccount.fromJson(json as Map<String, dynamic>);
      if (account == null) continue;
      bunker.addSigner(_restoreSigner(account));
      signerAccounts[account.pubkey] = account;
    }
  }

  NostrSigner _restoreSigner(SignerAccount account) => switch (account) {
    Nip07Account() => Nip07Signer(publicKey: account.pubkey),
    Nip46Account(:final connection) => remoteSigners.restore(
      connection,
      account.pubkey,
    ),
    Nip55Account(:final package) => Nip55Signer(
      publicKey: account.pubkey,
      signerApp: Nip55SignerApp(package: package),
    ),
  };

  List<Map<String, dynamic>> _appsJson() => [
    for (final app in bunker.apps) app.toJson(),
  ];
}

/// Gives [repository] to the widgets below, see [Repository.of]. They listen
/// to it for its changes.
class RepositoryScope extends InheritedWidget {
  final Repository repository;

  const RepositoryScope({
    super.key,
    required this.repository,
    required super.child,
  });

  @override
  bool updateShouldNotify(RepositoryScope oldWidget) =>
      repository != oldWidget.repository;
}
