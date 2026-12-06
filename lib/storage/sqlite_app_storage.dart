import 'dart:convert';
import 'dart:typed_data';

import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:sqlite3/sqlite3.dart';

class SqliteAppStorage implements AppStorage {
  static const _schemaVersion = 5;

  final Database _db;

  late final _putRequest = _db.prepare(
    'INSERT OR REPLACE INTO requests '
    '(key, app_id, status, command, date, json, signed_id, link_id) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
  );
  late final _putSetting = _db.prepare(
    'INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)',
  );

  SqliteAppStorage._(this._db) {
    _db.execute('PRAGMA journal_mode = WAL');
    // what a request no longer holds must not stay in the free pages
    _db.execute('PRAGMA secure_delete = ON');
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
      case final version when version < _schemaVersion:
        storage._migrateFrom(version);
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
      json TEXT NOT NULL,
      signed_id TEXT,
      link_id TEXT
    ) STRICT;
    CREATE INDEX IF NOT EXISTS requests_by_date ON requests (date);
    CREATE INDEX IF NOT EXISTS requests_by_app
      ON requests (app_id, status, date);
    CREATE INDEX IF NOT EXISTS requests_by_status ON requests (status, date);
    $_createLinkIndexes
  ''');

  /// `signed_id` is [BunkerRequest.signedId]. `link_id` is the one of the
  /// request that [linkedJson] left the version to.
  static const _createLinkIndexes = '''
    CREATE INDEX requests_by_signed_id ON requests (signed_id)
      WHERE signed_id IS NOT NULL;
    CREATE INDEX requests_by_link_id ON requests (link_id)
      WHERE link_id IS NOT NULL;
  ''';

  void _createAppImagesTable() => _db.execute('''
    CREATE TABLE IF NOT EXISTS app_images (
      app_id TEXT PRIMARY KEY,
      image BLOB NOT NULL
    ) STRICT;
  ''');

  void _migrateFrom(int version) => _transaction(() {
    if (version == 1) _migrateFrom1();
    // version 2 kept no app pictures
    if (version <= 2) _createAppImagesTable();
    // version 3 kept a copy of every version replaced, which stays
    if (version == 2 || version == 3) {
      _db.execute('''
        ALTER TABLE requests ADD COLUMN signed_id TEXT;
        ALTER TABLE requests ADD COLUMN link_id TEXT;
        $_createLinkIndexes
      ''');
    }
    if (version >= 2) _forgetTexts();
    _db.userVersion = _schemaVersion;
  });

  /// Up to version 4, the requests kept the texts that [BunkerRequest.toJson]
  /// now leaves out.
  void _forgetTexts() {
    const pageSize = 500;
    var lastRowid = 0;
    while (true) {
      final rows = _db.select(
        'SELECT rowid, json FROM requests WHERE rowid > ? '
        "AND command IN ('nip04_encrypt', 'nip44_encrypt') "
        'ORDER BY rowid LIMIT ?',
        [lastRowid, pageSize],
      );
      if (rows.isEmpty) break;
      for (final row in rows) {
        _db.execute('UPDATE requests SET json = ? WHERE rowid = ?', [
          jsonEncode(_decode(row).toJson()),
          row['rowid'],
        ]);
      }
      lastRowid = rows.last['rowid'] as int;
    }
  }

  /// Version 1 kept the requests by the id their app gave them, and by the
  /// pubkey of that app.
  void _migrateFrom1() {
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
  }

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
  Future<BunkerRequest?> getRequest(String key) async => _readRequest(key);

  @override
  Future<void> putRequest(BunkerRequest request) async =>
      _transaction(() => _writeRequest(request));

  @override
  Future<void> updateRequest(
    String key,
    BunkerRequest? Function(BunkerRequest? request) change,
  ) async => _transaction(() {
    final changed = change(_readRequest(key));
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
    return [for (final row in rows) _decode(row)..replaced = null];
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
  Future<void> deleteRequests(Iterable<String> keys) async => _delete(
    'WHERE key IN (SELECT value FROM json_each(?))',
    [jsonEncode(keys.toList())],
  );

  @override
  Future<void> deleteRequestsWhere(RequestQuery query) async {
    final (where, arguments) = _where(query);
    _delete(where, arguments);
  }

  void _delete(String where, List<Object?> arguments) => _transaction(() {
    // without a condition, no request stays
    if (where.isNotEmpty) _copyLinks(where, arguments);
    _db.execute('DELETE FROM requests $where', arguments);
  });

  /// Gives a copy of the version they replaced to the requests that link to
  /// those of [where], which go, unless they go too.
  void _copyLinks(String where, List<Object?> arguments) {
    final links = _db.select(
      '''
      SELECT DISTINCT linked.key FROM requests gone
      JOIN requests linked ON linked.link_id = gone.signed_id
      WHERE gone.key IN (SELECT key FROM requests $where)
        AND linked.key NOT IN (SELECT key FROM requests $where)
      ''',
      [...arguments, ...arguments],
    );
    for (final row in links) {
      _insertRequest(_readRequest(row['key'] as String)!);
    }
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

  BunkerRequest? _readRequest(String key) {
    final rows = _db.select(
      'SELECT json, link_id FROM requests WHERE key = ?',
      [key],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    final linkId = row['link_id'];
    if (linkId == null) return _decode(row);

    final signer = _db.select(
      'SELECT json FROM requests WHERE signed_id = ? LIMIT 1',
      [linkId],
    );
    return followLink(
      jsonDecode(row['json'] as String),
      _decode(signer.single),
    );
  }

  /// Adds [request], or replaces the one with its key, in a transaction.
  void _writeRequest(BunkerRequest request) {
    _copyLinks('WHERE key = ? AND signed_id IS NOT ?', [
      request.key,
      request.signedId,
    ]);

    final replacedId = replacedIdOf(request);
    final isSigned =
        replacedId != null &&
        _db.select(
          'SELECT 1 FROM requests WHERE signed_id = ? AND key != ? LIMIT 1',
          [replacedId, request.key],
        ).isNotEmpty;
    _insertRequest(request, linkId: isSigned ? replacedId : null);
  }

  void _insertRequest(BunkerRequest request, {String? linkId}) =>
      _putRequest.execute([
        request.key,
        request.appId,
        request.status.name,
        commandOf(request),
        request.date.microsecondsSinceEpoch,
        jsonEncode(linkId == null ? request.toJson() : linkedJson(request)),
        request.signedId,
        linkId,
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
