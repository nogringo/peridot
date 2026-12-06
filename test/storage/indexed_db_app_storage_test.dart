@TestOn('browser')
library;

import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/config.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/indexed_db_app_storage.dart';
import 'package:peridot/storage/open_app_storage_web.dart';
import 'package:peridot/storage/setting_keys.dart';
import 'package:web/web.dart' as web;

import 'app_storage_contract.dart';

var _databases = 0;

String _newName() =>
    'peridot_test_${DateTime.now().microsecondsSinceEpoch}_${_databases++}';

void main() {
  appStorageContract(() => IndexedDbAppStorage.open(_newName()));

  test('a new database starts with the initial data, once', () async {
    final name = _newName();
    final storage = await IndexedDbAppStorage.open(
      name,
      initialData: () async => initialData,
    );
    await expectInitialData(storage);
    await storage.deleteRequests([request('kept').key]);
    await storage.close();

    var asked = false;
    final reopened = await IndexedDbAppStorage.open(
      name,
      initialData: () async {
        asked = true;
        return initialData;
      },
    );
    expect(asked, isFalse);
    expect(idsOf(await reopened.findRequests(const RequestQuery())), [
      'badEvent',
    ]);
    await reopened.close();
  });

  test('imports the sembast database, then deletes it', () async {
    final open = web.window.indexedDB.open(sembastDatabaseName, 1);
    open.onupgradeneeded = ((web.Event _) {
      final db = open.result as web.IDBDatabase;
      db
          .createObjectStore(
            'entry',
            web.IDBObjectStoreParameters(autoIncrement: true),
          )
          .put(
            {
              'store': '_main',
              'key': SettingKeys.usersPubkeys,
              'value': ['user1'],
            }.jsify(),
          );
    }).toJS;
    (await idbResult(open) as web.IDBDatabase).close();

    final storage = await openAppStorage();
    expect(await storage.readSettings(), {
      SettingKeys.usersPubkeys: ['user1'],
    });
    await storage.close();

    Future<List<String>> names() async => [
      for (final db in (await web.window.indexedDB.databases().toDart).toDart)
        db.name,
    ];
    while ((await names()).contains(sembastDatabaseName)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  });

  test('a version 1 database moves its requests to their key', () async {
    final name = _newName();
    final requests = [
      for (var i = 0; i < 50; i++)
        request(
          'req$i',
          minute: i,
          status: i.isEven
              ? BunkerRequestStatus.pending
              : BunkerRequestStatus.processed,
        ),
    ];
    final toUser = request('toUser', bunkerPubkey: 'user1');
    await _createVersion1(name, [...requests, toUser]);

    var asked = false;
    final storage = await IndexedDbAppStorage.open(
      name,
      initialData: () async {
        asked = true;
        return initialData;
      },
    );

    expect(asked, isFalse);
    expect(await storage.countRequests(const RequestQuery()), 51);
    expect(
      await storage.countRequests(
        const RequestQuery(status: BunkerRequestStatus.pending),
      ),
      26,
    );
    final ofListeningApp = await storage.findRequests(
      RequestQuery(appId: listeningApp.id),
    );
    expect(idsOf(ofListeningApp), ['toUser']);
    final moved = await storage.getRequest(requests[49].key);
    expect(moved!.originalRequest.id, 'req49');
    expect(moved.status, BunkerRequestStatus.processed);
    expect(await storage.getRequest('req49'), isNull);
    expect(await storage.readAppImages(), isEmpty);
    await storage.close();
  });

  test('a version 2 database gets a place for app pictures', () async {
    final name = _newName();
    await _createVersion2(name);

    final storage = await IndexedDbAppStorage.open(name);
    expect(await storage.readSettings(), {
      'user_pubkeys': ['user1'],
    });
    await storage.putAppImage('app1', Uint8List.fromList([1]));
    expect(await storage.readAppImages(), {
      'app1': [1],
    });
    await storage.close();
  });

  test(
    'a version 3 database keeps its requests, and links from then on',
    () async {
      final name = _newName();
      await _createVersion2(name, version: 3);
      final first = signedList('first', 'bob');
      final second = signedList('second', 'carol', replacing: first);

      final storage = await IndexedDbAppStorage.open(name);
      expect(await storage.readSettings(), isNotEmpty);
      await storage.putRequest(first);
      await storage.putRequest(second);
      await storage.close();

      final db =
          await idbResult(web.window.indexedDB.open(name)) as web.IDBDatabase;
      final row = await idbResult(
        db
            .transaction('requests'.toJS)
            .objectStore('requests')
            .get(second.key.toJS),
      ) as JSObject;
      db.close();
      expect((row['linkId'] as JSString).toDart, first.signedId);
      expect((row['json'] as JSString).toDart, isNot(contains('list of bob')));
    },
  );

  test('a version 4 database forgets the texts it encrypted', () async {
    final name = _newName();
    final processed = encryption('processed', BunkerRequestStatus.processed);
    final blocked = encryption('blocked', BunkerRequestStatus.blocked);
    await _createVersion2(name, version: 4, requests: [processed, blocked]);

    final storage = await IndexedDbAppStorage.open(name);
    await expectTexts(storage, {processed: '', blocked: secretText});
    await storage.close();
  });
}

/// Version 3 only added the app pictures, and version 4 two indexes.
Future<void> _createVersion2(
  String name, {
  int version = 2,
  List<BunkerRequest> requests = const [],
}) async {
  final open = web.window.indexedDB.open(name, version);
  open.onupgradeneeded = ((web.Event _) {
    final db = open.result as web.IDBDatabase;
    db
        .createObjectStore('settings')
        .put(jsonEncode(['user1']).toJS, SettingKeys.usersPubkeys.toJS);
    db.createObjectStore('meta').put(true.toJS, 'filled'.toJS);
    final store = db.createObjectStore('requests');
    store.createIndex('by_date', 'date'.toJS);
    store.createIndex('by_app', ['appId', 'date'].jsify()!);
    store.createIndex(
      'by_app_and_status',
      ['appId', 'status', 'date'].jsify()!,
    );
    store.createIndex('by_status', ['status', 'date'].jsify()!);
    if (version >= 3) db.createObjectStore('app_images');
    if (version >= 4) {
      store.createIndex('by_signed_id', 'signedId'.toJS);
      store.createIndex('by_link_id', 'linkId'.toJS);
    }
    for (final request in requests) {
      final row = JSObject()
        ..['appId'] = request.appId.toJS
        ..['status'] = request.status.name.toJS
        ..['command'] = commandOf(request).toJS
        ..['date'] = request.date.microsecondsSinceEpoch.toJS
        ..['json'] = jsonEncode(version4Json(request)).toJS;
      store.put(row, request.key.toJS);
    }
  }).toJS;
  (await idbResult(open) as web.IDBDatabase).close();
}

Future<void> _createVersion1(String name, List<BunkerRequest> requests) async {
  final open = web.window.indexedDB.open(name, 1);
  open.onupgradeneeded = ((web.Event _) {
    final db = open.result as web.IDBDatabase;
    db
        .createObjectStore('settings')
        .put(jsonEncode([listeningApp.toJson()]).toJS, SettingKeys.apps.toJS);
    db.createObjectStore('meta').put(true.toJS, 'filled'.toJS);
    final store = db.createObjectStore('requests');
    store.createIndex('by_date', 'date'.toJS);
    store.createIndex('by_app', ['appPubkey', 'date'].jsify()!);
    store.createIndex(
      'by_app_and_status',
      ['appPubkey', 'status', 'date'].jsify()!,
    );
    store.createIndex('by_status', ['status', 'date'].jsify()!);
    for (final request in requests) {
      final row = JSObject()
        ..['appPubkey'] = appPubkeyOf(request).toJS
        ..['status'] = request.status.name.toJS
        ..['command'] = commandOf(request).toJS
        ..['date'] = request.date.microsecondsSinceEpoch.toJS
        ..['json'] = jsonEncode(version1Json(request)).toJS;
      store.put(row, request.originalRequest.id.toJS);
    }
  }).toJS;
  (await idbResult(open) as web.IDBDatabase).close();
}
