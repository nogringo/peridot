import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/setting_keys.dart';
import 'package:web/web.dart' as web;

/// Keeps the settings, the requests and the app pictures in IndexedDB. The requests are indexed
/// so that a query only walks what it returns.
class IndexedDbAppStorage implements AppStorage {
  static const _version = 5;

  static const _settings = 'settings';
  static const _requests = 'requests';
  static const _meta = 'meta';
  static const _appImages = 'app_images';
  static const _filledKey = 'filled';

  static const _byDate = 'by_date';
  static const _byApp = 'by_app';
  static const _byAppAndStatus = 'by_app_and_status';
  static const _byStatus = 'by_status';
  static const _bySignedId = 'by_signed_id';
  static const _byLinkId = 'by_link_id';

  final web.IDBDatabase _db;

  IndexedDbAppStorage._(this._db);

  /// Opens the database [name]. The first time, it gets [initialData], in
  /// the transaction that marks it filled, so a closed tab never leaves it
  /// half written.
  static Future<IndexedDbAppStorage> open(
    String name, {
    Future<AppData> Function()? initialData,
  }) async {
    final request = web.window.indexedDB.open(name, _version);
    request.onupgradeneeded = ((web.IDBVersionChangeEvent event) {
      final db = request.result as web.IDBDatabase;
      switch (event.oldVersion) {
        case 0:
          _create(db);
        case 1:
          _migrateFrom1(request.transaction!);
          db.createObjectStore(_appImages);
        case 2:
          db.createObjectStore(_appImages);
      }
      final requests = request.transaction!.objectStore(_requests);
      if (event.oldVersion < 4) {
        requests.createIndex(_bySignedId, 'signedId'.toJS);
        requests.createIndex(_byLinkId, 'linkId'.toJS);
      }
      if (event.oldVersion >= 2) _forgetTexts(requests);
    }).toJS;
    final storage = IndexedDbAppStorage._(
      await idbResult(request) as web.IDBDatabase,
    );

    if (initialData != null) await storage._fillOnce(initialData);
    return storage;
  }

  static void _create(web.IDBDatabase db) {
    db.createObjectStore(_settings);
    db.createObjectStore(_meta);
    db.createObjectStore(_appImages);
    final requests = db.createObjectStore(_requests);
    requests.createIndex(_byDate, 'date'.toJS);
    requests.createIndex(_byStatus, _keyPath(['status', 'date']));
    _createAppIndexes(requests);
  }

  static void _createAppIndexes(web.IDBObjectStore requests) {
    requests.createIndex(_byApp, _keyPath(['appId', 'date']));
    requests.createIndex(
      _byAppAndStatus,
      _keyPath(['appId', 'status', 'date']),
    );
  }

  /// Version 1 kept the requests by the id their app gave them, and by the
  /// pubkey of that app. The upgrade transaction stays open until the cursor
  /// is done.
  static void _migrateFrom1(web.IDBTransaction transaction) {
    final requests = transaction.objectStore(_requests);
    requests.deleteIndex(_byApp);
    requests.deleteIndex(_byAppAndStatus);
    _createAppIndexes(requests);

    final appsRequest = transaction
        .objectStore(_settings)
        .get(SettingKeys.apps.toJS);
    appsRequest.onsuccess = ((web.Event _) {
      final json = appsRequest.result as JSString?;
      _moveRequests(
        requests,
        appsIn({if (json != null) SettingKeys.apps: jsonDecode(json.toDart)}),
      );
    }).toJS;
  }

  static void _moveRequests(web.IDBObjectStore requests, List<App> apps) {
    final cursorRequest = requests.openCursor();
    cursorRequest.onsuccess = ((web.Event _) {
      final cursor = cursorRequest.result as web.IDBCursorWithValue?;
      if (cursor == null) return;

      final json = jsonDecode((cursor.value as _Row).json);
      final request = BunkerRequest.fromJson(json, apps: apps);
      // the cursor also comes across the rows already moved to their key
      if (cursor.primaryKey.dartify() != request.key) {
        requests.put(_Row.of(request), request.key.toJS);
        cursor.delete();
      }
      cursor.continue_();
    }).toJS;
  }

  /// Up to version 4, the requests kept the texts that [BunkerRequest.toJson]
  /// now leaves out.
  static void _forgetTexts(web.IDBObjectStore requests) {
    _walkCursor(requests.openCursor(), (cursor, row) {
      if (row.command == Nip46Commands.nip04Encrypt.method ||
          row.command == Nip46Commands.nip44Encrypt.method) {
        cursor.update(_Row.of(row.request));
      }
      return true;
    }).ignore();
  }

  Future<void> _fillOnce(Future<AppData> Function() initialData) async {
    final meta = _db.transaction(_meta.toJS).objectStore(_meta);
    if (await idbResult(meta.get(_filledKey.toJS)) != null) return;

    final data = await initialData();
    final transaction = _db.transaction(
      [_settings.toJS, _requests.toJS, _meta.toJS].toJS,
      'readwrite',
    );
    _putSettings(transaction, data.settings);
    final requests = transaction.objectStore(_requests);
    for (final request in readableRequests(data)) {
      requests.put(_Row.of(request), request.key.toJS);
    }
    transaction.objectStore(_meta).put(true.toJS, _filledKey.toJS);
    await _completion(transaction);
  }

  @override
  Future<Map<String, Object?>> readSettings() async {
    final (keys, values) = await _readAll<JSString>(_settings);
    return {
      for (var i = 0; i < keys.length; i++)
        keys[i]: jsonDecode(values[i].toDart),
    };
  }

  @override
  Future<void> writeSettings(Map<String, Object?> values) {
    final transaction = _db.transaction(_settings.toJS, 'readwrite');
    _putSettings(transaction, values);
    return _completion(transaction);
  }

  @override
  Future<BunkerRequest?> getRequest(String key) =>
      _read(_db.transaction(_requests.toJS).objectStore(_requests), key);

  @override
  Future<void> putRequest(BunkerRequest request) =>
      _write((requests) => _put(requests, request));

  @override
  Future<void> updateRequest(
    String key,
    BunkerRequest? Function(BunkerRequest? request) change,
  ) => _write((requests) async {
    final changed = change(await _read(requests, key));
    if (changed != null) await _put(requests, changed);
  });

  /// Runs [write] in one transaction, which it must keep active: it awaits
  /// nothing but the requests it makes to the store.
  Future<void> _write(
    Future<void> Function(web.IDBObjectStore requests) write,
  ) async {
    final transaction = _db.transaction(_requests.toJS, 'readwrite');
    final completion = _completion(transaction)..ignore();
    try {
      await write(transaction.objectStore(_requests));
    } catch (_) {
      // it has an error when it already aborted by itself
      if (transaction.error == null) transaction.abort();
      rethrow;
    }
    await completion;
  }

  static Future<BunkerRequest?> _read(
    web.IDBObjectStore requests,
    String key,
  ) async {
    final row = await idbResult(requests.get(key.toJS)) as _Row?;
    final linkId = row?.linkId;
    if (row == null || linkId == null) return row?.request;

    final signer = requests.index(_bySignedId).get(linkId.toJS);
    return followLink(
      jsonDecode(row.json),
      (await idbResult(signer) as _Row).request,
    );
  }

  /// Adds [request], or replaces the one with its key.
  static Future<void> _put(
    web.IDBObjectStore requests,
    BunkerRequest request,
  ) async {
    final key = request.key;
    final old = await idbResult(requests.get(key.toJS)) as _Row?;
    if (old != null && old.signedId != request.signedId) {
      await _copyLinks(requests, old, goes: (linked, _) => linked == key);
    }

    String? linkId;
    if (replacedIdOf(request) case final replacedId?) {
      final signers = await idbResult(
        requests.index(_bySignedId).getAllKeys(replacedId.toJS),
      );
      final isSigned = (signers as JSArray<JSString>).toDart.any(
        (signer) => signer.toDart != key,
      );
      if (isSigned) linkId = replacedId;
    }
    requests.put(_Row.of(request, linkId: linkId), key.toJS);
  }

  /// Gives a copy of the version they replaced to the requests that link to
  /// the one of [row], which goes, unless each [goes] too.
  static Future<void> _copyLinks(
    web.IDBObjectStore requests,
    _Row row, {
    required bool Function(String key, _Row linked) goes,
  }) async {
    final signedId = row.signedId;
    if (signedId == null) return;
    await _walkCursor(requests.index(_byLinkId).openCursor(signedId.toJS), (
      cursor,
      linked,
    ) {
      if (!goes((cursor.primaryKey as JSString).toDart, linked)) {
        final copied = followLink(jsonDecode(linked.json), row.request);
        cursor.update(_Row.of(copied));
      }
      return true;
    });
  }

  @override
  Future<List<BunkerRequest>> findRequests(
    RequestQuery query, {
    int offset = 0,
    int? limit,
  }) async {
    final found = <BunkerRequest>[];
    if (limit == 0) return found;

    var skipped = 0;
    await _walk(_db.transaction(_requests.toJS), query, (_, row) {
      if (skipped < offset) {
        skipped++;
        return true;
      }
      found.add(row.request..replaced = null);
      return limit == null || found.length < limit;
    });
    return found;
  }

  @override
  Future<int> countRequests(RequestQuery query) async {
    final transaction = _db.transaction(_requests.toJS);
    if (query.command == null) {
      final (index, range) = _indexFor(query);
      final store = transaction.objectStore(_requests);
      final count = await idbResult(store.index(index).count(range));
      return (count as JSNumber).toDartInt;
    }

    var count = 0;
    await _walk(transaction, query, (_, _) {
      count++;
      return true;
    });
    return count;
  }

  @override
  Future<void> deleteRequests(Iterable<String> keys) =>
      _write((requests) async {
        final gone = keys.toSet();
        for (final key in gone) {
          final row = await idbResult(requests.get(key.toJS)) as _Row?;
          if (row == null) continue;
          await _copyLinks(
            requests,
            row,
            goes: (linked, _) => gone.contains(linked),
          );
          requests.delete(key.toJS);
        }
      });

  @override
  Future<void> deleteRequestsWhere(RequestQuery query) => _write((
    requests,
  ) async {
    if (query.appId == null && query.status == null && query.command == null) {
      requests.clear();
      return;
    }
    final copies = <Future<void>>[];
    await _walk(requests.transaction, query, (cursor, row) {
      if (row.signedId != null) {
        copies.add(
          _copyLinks(requests, row, goes: (_, linked) => linked.matches(query)),
        );
      }
      cursor.delete();
      return true;
    });
    await Future.wait(copies);
  });

  @override
  Future<Map<String, Uint8List>> readAppImages() async {
    final (keys, values) = await _readAll<JSUint8Array>(_appImages);
    return {for (var i = 0; i < keys.length; i++) keys[i]: values[i].toDart};
  }

  @override
  Future<void> putAppImage(String appId, Uint8List image) {
    final transaction = _db.transaction(_appImages.toJS, 'readwrite');
    transaction.objectStore(_appImages).put(image.toJS, appId.toJS);
    return _completion(transaction);
  }

  @override
  Future<void> deleteAppImages(Iterable<String> appIds) {
    final transaction = _db.transaction(_appImages.toJS, 'readwrite');
    final store = transaction.objectStore(_appImages);
    for (final appId in appIds) {
      store.delete(appId.toJS);
    }
    return _completion(transaction);
  }

  @override
  Future<void> close() async => _db.close();

  /// The keys and the values of the store [name], in the same order.
  Future<(List<String>, List<T>)> _readAll<T extends JSAny>(String name) async {
    final store = _db.transaction(name.toJS).objectStore(name);
    final keysRequest = store.getAllKeys();
    final valuesRequest = store.getAll();

    final keys = (await idbResult(keysRequest) as JSArray<JSString>).toDart;
    final values = (await idbResult(valuesRequest) as JSArray<T>).toDart;
    return ([for (final key in keys) key.toDart], values);
  }

  static void _putSettings(
    web.IDBTransaction transaction,
    Map<String, Object?> values,
  ) {
    final store = transaction.objectStore(_settings);
    values.forEach((key, value) => store.put(jsonEncode(value).toJS, key.toJS));
  }

  /// Walks the requests matching [query], the newest first, until [visit]
  /// returns false. Everything happens in the cursor callbacks, which keeps
  /// [transaction] alive.
  static Future<void> _walk(
    web.IDBTransaction transaction,
    RequestQuery query,
    bool Function(web.IDBCursorWithValue cursor, _Row row) visit,
  ) {
    final (index, range) = _indexFor(query);
    return _walkCursor(
      transaction.objectStore(_requests).index(index).openCursor(range, 'prev'),
      (cursor, row) => !row.matches(query) || visit(cursor, row),
    );
  }

  /// Gives [visit] each row of the cursor that [request] opens, until it
  /// returns false.
  static Future<void> _walkCursor(
    web.IDBRequest request,
    bool Function(web.IDBCursorWithValue cursor, _Row row) visit,
  ) {
    final completer = Completer<void>();
    request.onsuccess = ((web.Event _) {
      final cursor = request.result as web.IDBCursorWithValue?;
      if (cursor == null) return completer.complete();

      if (!visit(cursor, cursor.value as _Row)) return completer.complete();
      cursor.continue_();
    }).toJS;
    request.onerror = ((web.Event _) => completer.completeError(
      StateError('IndexedDB cursor failed: ${request.error?.message}'),
    )).toJS;
    return completer.future;
  }

  static (String, web.IDBKeyRange?) _indexFor(RequestQuery query) {
    final app = query.appId;
    final status = query.status?.name;
    if (app != null && status != null) {
      return (_byAppAndStatus, _datesOf([app, status]));
    }
    if (app != null) return (_byApp, _datesOf([app]));
    if (status != null) return (_byStatus, _datesOf([status]));
    return (_byDate, null);
  }

  /// Every date under [prefix], in an index that ends with the date.
  static web.IDBKeyRange _datesOf(List<String> prefix) => web.IDBKeyRange.bound(
    [...prefix, double.negativeInfinity].jsify(),
    [...prefix, double.infinity].jsify(),
  );

  static JSAny _keyPath(List<String> fields) =>
      [for (final field in fields) field.toJS].toJS;

  static Future<void> _completion(web.IDBTransaction transaction) {
    final completer = Completer<void>();
    void fail(web.Event _) {
      if (completer.isCompleted) return;
      completer.completeError(
        StateError('IndexedDB write failed: ${transaction.error?.message}'),
      );
    }

    transaction.oncomplete = ((web.Event _) => completer.complete()).toJS;
    transaction.onerror = fail.toJS;
    transaction.onabort = fail.toJS;
    return completer.future;
  }
}

/// A request as IndexedDB keeps it: the fields the indexes need, and the
/// whole request as JSON.
extension type _Row._(JSObject _) implements JSObject {
  external factory _Row({
    String appId,
    String status,
    String command,
    int date,
    String json,
    String? signedId,
    String? linkId,
  });

  /// With [linkId], the [BunkerRequest.signedId] of the request that
  /// [linkedJson] leaves the version to.
  factory _Row.of(BunkerRequest request, {String? linkId}) => _Row(
    appId: request.appId,
    status: request.status.name,
    command: commandOf(request),
    date: request.date.microsecondsSinceEpoch,
    json: jsonEncode(linkId == null ? request.toJson() : linkedJson(request)),
    signedId: request.signedId,
    linkId: linkId,
  );

  external String get appId;
  external String get status;
  external String get command;
  external String get json;
  external String? get signedId;
  external String? get linkId;

  bool matches(RequestQuery query) =>
      (query.appId == null || query.appId == appId) &&
      (query.status == null || query.status!.name == status) &&
      (query.command == null || query.command == command);

  BunkerRequest get request => BunkerRequest.fromJson(jsonDecode(json));
}

Future<JSAny?> idbResult(web.IDBRequest request) {
  final completer = Completer<JSAny?>();
  request.onsuccess = ((web.Event _) => completer.complete(
    request.result,
  )).toJS;
  request.onerror = ((web.Event _) => completer.completeError(
    StateError('IndexedDB request failed: ${request.error?.message}'),
  )).toJS;
  return completer.future;
}
