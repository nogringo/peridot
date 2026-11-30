import 'dart:async';
import 'dart:convert';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:nostr_bunker/nostr_bunker.dart';
import 'package:peridot/config.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/services/notification_service.dart';
import 'package:peridot/utils/get_database.dart';
import 'package:sembast/sembast.dart' as sembast;

// TODO add an option on the settings page to remove the client tag for new apps
// TODO be able to edit the json
// TODO show a diferent request screeen for know kinds like 0, 5
// TODO check cascading delete
// TODO import export apps
// TODO stop using sembast
// TODO protect private keys on web: secure storage keeps its AES key in localStorage, readable from any nogringo.github.io page

class Repository extends Controller {
  static late final Repository to;
  static late final Bunker bunker;
  static late final MetadataFetcher metadataFetcher;
  static late final OutboxFetcher contactListFetcher;

  bool isAppLoaded = false;
  Set<String> usersPubkeys = {};
  Map<String, int> appLastUsed = {};

  StreamSubscription<void>? bunkerChangesSub;
  StreamSubscription<Nip46Request>? pendingRequestsSub;
  StreamSubscription<Nip46Request>? blockedRequestsSub;
  StreamSubscription<Nip46Request>? processedRequestsSub;

  late sembast.Database db;

  Future<void> loadApp() async {
    if (isAppLoaded) return;
    isAppLoaded = true;

    db = await getDatabase(databaseName);
    await loadBunkerState();
    update();

    // The bunker also edits its apps itself, on a connect, logout or switch_relays.
    bunkerChangesSub = bunker.changes.listen((_) {
      update();
      saveBunkerState();
    });
    bunker.start();

    pendingRequestsSub = bunker.pendingRequestsStream.listen((req) {
      final reqObj = BunkerRequest(
        originalRequest: req,
        status: BunkerRequestStatus.pending,
      );
      var store = sembast.stringMapStoreFactory.store('requests');
      store.record(req.id).put(db, reqObj.toJson());

      final app = bunker.getApp(req);

      final context = AppRoutes.navigatorKey.currentContext;
      if (context != null && context.mounted) {
        final l10n = AppLocalizations.of(context)!;
        final appName = app?.name ?? l10n.deletedApp;
        NotificationService.to.showNotification(
          title: l10n.newPendingRequest,
          body: l10n.newPendingRequestBody(appName),
        );
      }
      update();
    });

    blockedRequestsSub = bunker.blockedRequestsStream.listen((req) {
      final reqObj = BunkerRequest(
        originalRequest: req,
        status: BunkerRequestStatus.blocked,
      );
      var store = sembast.stringMapStoreFactory.store('requests');
      store.record(req.id).put(db, reqObj.toJson());
    });

    processedRequestsSub = bunker.processedRequestsStream.listen((req) async {
      final reqObj = BunkerRequest(
        originalRequest: req,
        status: BunkerRequestStatus.processed,
      );
      var store = sembast.stringMapStoreFactory.store('requests');
      await store.record(req.id).put(db, reqObj.toJson());

      // Update last used timestamp for the app
      appLastUsed[req.appPubkey] = DateTime.now().millisecondsSinceEpoch;
      await saveAppLastUsed();
    });
  }

  Future<void> addAccount(String privateKey) async {
    final pubkey = Bip340.getPublicKey(privateKey);
    usersPubkeys.add(pubkey);
    bunker.addPrivateKey(privateKey);
    update();
    await saveBunkerState();
  }

  Future<void> removeAccount(String pubkey) async {
    usersPubkeys.remove(pubkey);
    bunker.removePrivateKey(pubkey);
    update();
    await saveBunkerState();
  }

  String? privateKeyOf(String pubkey) => bunker.privateKeys
      .where((privateKey) => Bip340.getPublicKey(privateKey) == pubkey)
      .firstOrNull;

  Future<void> removeApp(App app) async {
    bunker.removeApp(app);
    update();

    var appsStore = sembast.stringMapStoreFactory.store('apps');
    var requestsStore = sembast.stringMapStoreFactory.store('requests');

    final finder = sembast.Finder(
      filter: sembast.Filter.equals('originalRequest.appPubkey', app.appPubkey),
    );

    await Future.wait([
      appsStore.record(app.bunkerPubkey).delete(db),
      requestsStore.delete(db, finder: finder),
    ]);
  }

  Future<List<BunkerRequest>> getPendingAndBlockedRequests({
    String? appPubkey,
  }) async {
    var store = sembast.stringMapStoreFactory.store('requests');
    List<sembast.Filter> filters = [
      sembast.Filter.or([
        sembast.Filter.equals('status', BunkerRequestStatus.pending.name),
        sembast.Filter.equals('status', BunkerRequestStatus.blocked.name),
      ]),
    ];

    if (appPubkey != null) {
      filters.add(
        sembast.Filter.equals('originalRequest.appPubkey', appPubkey),
      );
    }

    final finder = sembast.Finder(filter: sembast.Filter.and(filters));
    final records = await store.find(db, finder: finder);
    return records
        .map((record) => BunkerRequest.fromJson(record.value))
        .toList();
  }

  Future<void> saveApps() async {
    var store = sembast.stringMapStoreFactory.store('apps');
    await db.transaction((txn) async {
      await store.delete(txn);
      for (final app in bunker.apps) {
        await store.record(app.bunkerPubkey).put(txn, app.toJson());
      }
    });
  }

  Future<void> loadApps() async {
    var store = sembast.stringMapStoreFactory.store('apps');
    final records = await store.find(db);
    for (final record in records) {
      bunker.addApp(App.fromJson(record.value));
    }
  }

  Future<void> saveRelays() async {
    var store = sembast.StoreRef.main();
    await store
        .record("default_bunker_relays")
        .put(db, bunker.defaultBunkerRelays);
  }

  Future<void> loadRelays() async {
    var store = sembast.StoreRef.main();
    final storedRelays = await store.record("default_bunker_relays").get(db);
    if (storedRelays == null) return;
    bunker.defaultBunkerRelays
      ..clear()
      ..addAll(List<String>.from(storedRelays as List));
  }

  Future<void> saveUsersPubkeys() async {
    var store = sembast.StoreRef.main();
    await store.record("user_pubkeys").put(db, usersPubkeys.toList());
  }

  Future<void> loadUsersPubkeys() async {
    var store = sembast.StoreRef.main();
    final storedUsersPubkeys = await store.record("user_pubkeys").get(db);
    if (storedUsersPubkeys == null) return;
    usersPubkeys.addAll(List<String>.from(storedUsersPubkeys as List));
  }

  Future<void> saveAppLastUsed() async {
    var store = sembast.StoreRef.main();
    await store.record("app_last_used").put(db, appLastUsed);
  }

  Future<void> loadAppLastUsed() async {
    var store = sembast.StoreRef.main();
    final storedAppLastUsed = await store.record("app_last_used").get(db);
    if (storedAppLastUsed == null) return;
    appLastUsed = Map<String, int>.from(storedAppLastUsed as Map);
  }

  Future<void> saveBunkerState() async {
    final storage = FlutterSecureStorage();

    await Future.wait([
      storage.write(
        key: StorageKeys.privateKeys,
        value: jsonEncode(bunker.privateKeys),
      ),

      saveApps(),
      saveRelays(),
      saveUsersPubkeys(),
    ]);
  }

  Future<void> loadBunkerState() async {
    final storage = FlutterSecureStorage();
    final storedPrivateKeys = await storage.read(key: StorageKeys.privateKeys);
    if (storedPrivateKeys == null) return;
    List<String> privateKeys = List<String>.from(jsonDecode(storedPrivateKeys));
    for (var privateKey in privateKeys) {
      bunker.addPrivateKey(privateKey);
    }

    await Future.wait([
      loadApps(),
      loadRelays(),
      loadUsersPubkeys(),
      loadAppLastUsed(),
    ]);
  }
}
