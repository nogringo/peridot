import 'dart:convert';
import 'dart:js_interop';

import 'package:peridot/config.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/indexed_db_app_storage.dart';
import 'package:peridot/storage/sembast_import.dart';
import 'package:web/web.dart' as web;

/// Opens the database, which the first time gets what the sembast database of
/// Peridot 1.6 and older holds, then deletes it.
Future<AppStorage> openAppStorage() async {
  final storage = await IndexedDbAppStorage.open(
    storageName,
    initialData: () async =>
        dataFromSembast(await _readSembastRows(sembastDatabaseName)),
  );
  // not awaited: it waits for the tabs that still run Peridot 1.6
  web.window.indexedDB.deleteDatabase(sembastDatabaseName);
  return storage;
}

/// The rows of the `entry` store sembast_web keeps, oldest first.
Future<List<Object?>> _readSembastRows(String name) async {
  final request = web.window.indexedDB.open(name);
  // Opening a missing database would create it: aborting the upgrade deletes it again
  request.onupgradeneeded = ((
    web.Event _,
  ) => request.transaction?.abort()).toJS;

  final web.IDBDatabase db;
  try {
    db = await idbResult(request) as web.IDBDatabase;
  } on StateError {
    return const [];
  }

  try {
    if (!db.objectStoreNames.contains('entry')) return const [];
    final entries = await idbResult(
      db.transaction('entry'.toJS).objectStore('entry').getAll(),
    );
    return [
      for (final entry in (entries as JSArray).toDart)
        jsonDecode(_stringify(entry)),
    ];
  } finally {
    db.close();
  }
}

// Through JSON, numbers stay ints as they were saved, where dartify would make them doubles under wasm
@JS('JSON.stringify')
external String _stringify(JSAny? value);
