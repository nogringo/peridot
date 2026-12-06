import 'dart:convert';
import 'dart:typed_data';

import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:sqlite3/sqlite3.dart';

class SqliteAppStorage implements AppStorage {
  static const _schemaVersion = 3;

  final Database _db;

  late final _putRequest = _db.prepare(
    'INSERT OR REPLACE INTO requests (key, app_id, status, command, date, json) '
    'VALUES (?, ?, ?, ?, ?, ?)',
  );
  late final _putSetting = _db.prepare(
    'INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)',
  );

  SqliteAppStorage._(this._db) {
    _db.execute('PRAGMA journal_mode = WAL');
  }

  /// Opens the database at [path]. A new one starts with [initialData],
  /// written in the transaction that creates its tables.
  static Future<SqliteAppStorage> open(
    String path, {
    Future<AppData> Function()? initialData,
  }) async {
    final storage = SqliteAppStorage._(sqlite3.open(path));
    switch (storage._db.userVersion) {
      case 0:
        storage._create(await initialData?.call());
      case 1:
        storage._migrateFrom1();
        storage._migrateFrom2();
      case 2:
        storage._migrateFrom2();
    }
    return storage;
  }

  factory SqliteAppStorage.inMemory() =>
      SqliteAppStorage._(sqlite3.openInMemory()).._create(null);

  void _create(AppData? initialData) => _transaction(() {
    _db.execute('''
      CREATE TABLE IF NOT EXISTS settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      ) STRICT;
    ''');
    _createRequestsTable();
    _createAppImagesTable();

    if (initialData != null) {
      initialData.settings.forEach(_writeSetting);
      readableRequests(initialData).forEach(_writeRequest);
    }
    _db.userVersion = _schemaVersion;
  });

  void _createRequestsTable() => _db.execute('''
    CREATE TABLE IF NOT EXISTS requests (
      key TEXT PRIMARY KEY,
      app_id TEXT NOT NULL,
      status TEXT NOT NULL,
      command TEXT NOT NULL,
      date INTEGER NOT NULL,
      json TEXT NOT NULL
    ) STRICT;
    CREATE INDEX IF NOT EXISTS requests_by_date ON requests (date);
    CREATE INDEX IF NOT EXISTS requests_by_app
      ON requests (app_id, status, date);
    CREATE INDEX IF NOT EXISTS requests_by_status ON requests (status, date);
  ''');

  void _createAppImagesTable() => _db.execute('''
    CREATE TABLE IF NOT EXISTS app_images (
      app_id TEXT PRIMARY KEY,
      image BLOB NOT NULL
    ) STRICT;
  ''');

  /// Version 1 kept the requests by the id their app gave them, and by the
  /// pubkey of that app.
  void _migrateFrom1() => _transaction(() {
    final apps = appsIn(_readSettings());
    _db.execute('''
      DROP INDEX requests_by_date;
      DROP INDEX requests_by_app;
      DROP INDEX requests_by_status;
      ALTER TABLE requests RENAME TO requests_v1;
    ''');
    _createRequestsTable();

    const pageSize = 500;
    var lastRowid = 0;
    while (true) {
      final rows = _db.select(
        'SELECT rowid, json FROM requests_v1 WHERE rowid > ? '
        'ORDER BY rowid LIMIT ?',
        [lastRowid, pageSize],
      );
      if (rows.isEmpty) break;
      for (final row in rows) {
        _writeRequest(
          BunkerRequest.fromJson(jsonDecode(row['json'] as String), apps: apps),
        );
      }
      lastRowid = rows.last['rowid'] as int;
    }

    _db.execute('DROP TABLE requests_v1');
    _db.userVersion = 2;
  });

  /// Version 2 kept no app pictures.
  void _migrateFrom2() => _transaction(() {
    _createAppImagesTable();
    _db.userVersion = _schemaVersion;
  });

  @override
  Future<Map<String, Object?>> readSettings() async => _readSettings();

  Map<String, Object?> _readSettings() => {
    for (final row in _db.select('SELECT key, value FROM settings'))
      row['key'] as String: jsonDecode(row['value'] as String),
  };

  @override
  Future<void> writeSettings(Map<String, Object?> values) async =>
      _transaction(() => values.forEach(_writeSetting));

  @override
  Future<BunkerRequest?> getRequest(String key) async {
    final rows = _db.select('SELECT json FROM requests WHERE key = ?', [key]);
    return rows.isEmpty ? null : _decode(rows.single);
  }

  @override
  Future<void> putRequest(BunkerRequest request) async =>
      _writeRequest(request);

  @override
  Future<void> updateRequest(
    String key,
    BunkerRequest? Function(BunkerRequest? request) change,
  ) async => _transaction(() {
    final rows = _db.select('SELECT json FROM requests WHERE key = ?', [key]);
    final changed = change(rows.isEmpty ? null : _decode(rows.single));
    if (changed != null) _writeRequest(changed);
  });

  @override
  Future<List<BunkerRequest>> findRequests(
    RequestQuery query, {
    int offset = 0,
    int? limit,
  }) async {
    final (where, arguments) = _where(query);
    final rows = _db.select(
      'SELECT json FROM requests $where ORDER BY date DESC LIMIT ? OFFSET ?',
      [...arguments, limit ?? -1, offset],
    );
    return rows.map(_decode).toList();
  }

  @override
  Future<int> countRequests(RequestQuery query) async {
    final (where, arguments) = _where(query);
    final rows = _db.select(
      'SELECT COUNT(*) AS count FROM requests $where',
      arguments,
    );
    return rows.single['count'] as int;
  }

  @override
  Future<void> deleteRequests(Iterable<String> keys) async => _transaction(() {
    for (final key in keys) {
      _db.execute('DELETE FROM requests WHERE key = ?', [key]);
    }
  });

  @override
  Future<void> deleteRequestsWhere(RequestQuery query) async {
    final (where, arguments) = _where(query);
    _db.execute('DELETE FROM requests $where', arguments);
  }

  @override
  Future<Map<String, Uint8List>> readAppImages() async => {
    for (final row in _db.select('SELECT app_id, image FROM app_images'))
      row['app_id'] as String: row['image'] as Uint8List,
  };

  @override
  Future<void> putAppImage(String appId, Uint8List image) async => _db.execute(
    'INSERT OR REPLACE INTO app_images (app_id, image) VALUES (?, ?)',
    [appId, image],
  );

  @override
  Future<void> deleteAppImages(Iterable<String> appIds) async =>
      _transaction(() {
        for (final appId in appIds) {
          _db.execute('DELETE FROM app_images WHERE app_id = ?', [appId]);
        }
      });

  @override
  Future<void> close() async {
    _putRequest.close();
    _putSetting.close();
    _db.close();
  }

  void _writeSetting(String key, Object? value) =>
      _putSetting.execute([key, jsonEncode(value)]);

  void _writeRequest(BunkerRequest request) => _putRequest.execute([
    request.key,
    request.appId,
    request.status.name,
    commandOf(request),
    request.date.microsecondsSinceEpoch,
    jsonEncode(request.toJson()),
  ]);

  static BunkerRequest _decode(Row row) =>
      BunkerRequest.fromJson(jsonDecode(row['json'] as String));

  static (String, List<Object?>) _where(RequestQuery query) {
    final conditions = <String>[];
    final arguments = <Object?>[];
    void match(String column, Object? value) {
      if (value == null) return;
      conditions.add('$column = ?');
      arguments.add(value);
    }

    match('app_id', query.appId);
    match('status', query.status?.name);
    match('command', query.command);
    return (
      conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')}',
      arguments,
    );
  }

  void _transaction(void Function() action) {
    _db.execute('BEGIN');
    try {
      action();
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }
}
