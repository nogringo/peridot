import 'dart:convert';

import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:sqlite3/sqlite3.dart';

class SqliteAppStorage implements AppStorage {
  static const _schemaVersion = 1;

  final Database _db;

  late final _putRequest = _db.prepare(
    'INSERT OR REPLACE INTO requests (id, app_pubkey, status, command, date, json) '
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
    if (storage._db.userVersion < _schemaVersion) {
      storage._create(await initialData?.call());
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
      CREATE TABLE IF NOT EXISTS requests (
        id TEXT PRIMARY KEY,
        app_pubkey TEXT NOT NULL,
        status TEXT NOT NULL,
        command TEXT NOT NULL,
        date INTEGER NOT NULL,
        json TEXT NOT NULL
      ) STRICT;
      CREATE INDEX IF NOT EXISTS requests_by_date ON requests (date);
      CREATE INDEX IF NOT EXISTS requests_by_app
        ON requests (app_pubkey, status, date);
      CREATE INDEX IF NOT EXISTS requests_by_status ON requests (status, date);
    ''');

    if (initialData != null) {
      initialData.settings.forEach(_writeSetting);
      readableRequests(initialData).forEach(_writeRequest);
    }
    _db.userVersion = _schemaVersion;
  });

  @override
  Future<Map<String, Object?>> readSettings() async => {
    for (final row in _db.select('SELECT key, value FROM settings'))
      row['key'] as String: jsonDecode(row['value'] as String),
  };

  @override
  Future<void> writeSettings(Map<String, Object?> values) async =>
      _transaction(() => values.forEach(_writeSetting));

  @override
  Future<BunkerRequest?> getRequest(String id) async {
    final rows = _db.select('SELECT json FROM requests WHERE id = ?', [id]);
    return rows.isEmpty ? null : _decode(rows.single);
  }

  @override
  Future<void> putRequest(BunkerRequest request) async =>
      _writeRequest(request);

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
  Future<void> deleteRequests(Iterable<String> ids) async => _transaction(() {
    for (final id in ids) {
      _db.execute('DELETE FROM requests WHERE id = ?', [id]);
    }
  });

  @override
  Future<void> deleteRequestsWhere(RequestQuery query) async {
    final (where, arguments) = _where(query);
    _db.execute('DELETE FROM requests $where', arguments);
  }

  @override
  Future<void> close() async {
    _putRequest.close();
    _putSetting.close();
    _db.close();
  }

  void _writeSetting(String key, Object? value) =>
      _putSetting.execute([key, jsonEncode(value)]);

  void _writeRequest(BunkerRequest request) => _putRequest.execute([
    request.originalRequest.id,
    request.originalRequest.appPubkey,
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

    match('app_pubkey', query.appPubkey);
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
