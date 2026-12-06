import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/setting_keys.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';
import 'package:sqlite3/sqlite3.dart';

import 'app_storage_contract.dart';

void main() {
  group('in memory', () {
    appStorageContract(() async => SqliteAppStorage.inMemory());
  });

  group('on disk', () {
    late Directory directory;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('peridot_sqlite_');
    });

    tearDown(() => directory.delete(recursive: true));

    String path() => '${directory.path}/peridot.sqlite';

    test('a new database starts with the initial data, once', () async {
      final storage = await SqliteAppStorage.open(
        path(),
        initialData: () async => initialData,
      );
      await expectInitialData(storage);
      await storage.deleteRequests([request('kept').key]);
      await storage.close();

      var asked = false;
      final reopened = await SqliteAppStorage.open(
        path(),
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

    test('a version 1 database moves its requests to their key', () async {
      final requests = [
        for (var i = 0; i < 1100; i++)
          request(
            'req$i',
            minute: i % 60,
            status: i.isEven
                ? BunkerRequestStatus.pending
                : BunkerRequestStatus.processed,
          ),
      ];
      final toUser = request('toUser', bunkerPubkey: 'user1');
      _createVersion1(path(), [...requests, toUser]);

      var asked = false;
      final storage = await SqliteAppStorage.open(
        path(),
        initialData: () async {
          asked = true;
          return initialData;
        },
      );

      expect(asked, isFalse);
      expect(await storage.countRequests(const RequestQuery()), 1101);
      expect(
        await storage.countRequests(
          const RequestQuery(status: BunkerRequestStatus.pending),
        ),
        551,
      );
      final ofListeningApp = await storage.findRequests(
        RequestQuery(appId: listeningApp.id),
      );
      expect(idsOf(ofListeningApp), ['toUser']);
      final moved = await storage.getRequest(requests[1099].key);
      expect(moved!.originalRequest.id, 'req1099');
      expect(moved.status, BunkerRequestStatus.processed);
      expect(await storage.readAppImages(), isEmpty);
      await storage.close();
    });

    test('a version 2 database gets a place for app pictures', () async {
      final version2 = await SqliteAppStorage.open(path());
      await version2.putRequest(request('kept'));
      await version2.close();
      final db = sqlite3.open(path());
      db.execute('DROP TABLE app_images');
      _dropLinks(db);
      db.userVersion = 2;
      db.close();

      final storage = await SqliteAppStorage.open(path());
      expect(await storage.getRequest(request('kept').key), isNotNull);
      await storage.putAppImage('app1', Uint8List.fromList([1]));
      expect(await storage.readAppImages(), {
        'app1': [1],
      });
      await storage.close();
      final reopened = sqlite3.open(path());
      expect(reopened.userVersion, 5);
      reopened.close();
    });

    test(
      'a version 3 database keeps its copies, and links from then on',
      () async {
        final first = signedList('first', 'bob');
        final second = signedList('second', 'carol', replacing: first);
        final version3 = await SqliteAppStorage.open(path());
        await version3.putRequest(second);
        await version3.close();
        final db = sqlite3.open(path());
        _dropLinks(db);
        db.userVersion = 3;
        db.close();

        final storage = await SqliteAppStorage.open(path());
        expect(
          (await storage.getRequest(second.key))!.replaced,
          isA<EventFound>(),
        );
        await storage.putRequest(first);
        await storage.putRequest(second);
        await storage.close();

        final reopened = sqlite3.open(path());
        final rows = reopened.select(
          'SELECT json, link_id FROM requests WHERE key = ?',
          [second.key],
        );
        expect(rows.single['link_id'], first.signedId);
        expect(rows.single['json'], isNot(contains('list of bob')));
        reopened.close();
      },
    );

    test('a version 4 database forgets the texts it encrypted', () async {
      final version4 = await SqliteAppStorage.open(path());
      final processed = encryption('processed', BunkerRequestStatus.processed);
      final blocked = encryption('blocked', BunkerRequestStatus.blocked);
      await version4.putRequest(processed);
      await version4.putRequest(blocked);
      await version4.close();
      final db = sqlite3.open(path());
      db.execute('UPDATE requests SET json = ? WHERE key = ?', [
        jsonEncode(version4Json(processed)),
        processed.key,
      ]);
      db.userVersion = 4;
      db.close();

      final storage = await SqliteAppStorage.open(path());
      await expectTexts(storage, {processed: '', blocked: secretText});
      await storage.deleteRequests([blocked.key]);
      await storage.close();

      for (final file in directory.listSync().cast<File>()) {
        expect(
          latin1.decode(file.readAsBytesSync()),
          isNot(contains(secretText)),
          reason: file.path,
        );
      }
    });
  });
}

/// Takes away what version 4 added.
void _dropLinks(Database db) => db.execute('''
  DROP INDEX requests_by_signed_id;
  DROP INDEX requests_by_link_id;
  ALTER TABLE requests DROP COLUMN signed_id;
  ALTER TABLE requests DROP COLUMN link_id;
''');

void _createVersion1(String path, List<BunkerRequest> requests) {
  final db = sqlite3.open(path);
  db.execute('''
    BEGIN;
    CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL) STRICT;
    CREATE TABLE requests (
      id TEXT PRIMARY KEY,
      app_pubkey TEXT NOT NULL,
      status TEXT NOT NULL,
      command TEXT NOT NULL,
      date INTEGER NOT NULL,
      json TEXT NOT NULL
    ) STRICT;
    CREATE INDEX requests_by_date ON requests (date);
    CREATE INDEX requests_by_app ON requests (app_pubkey, status, date);
    CREATE INDEX requests_by_status ON requests (status, date);
  ''');
  db.execute('INSERT INTO settings VALUES (?, ?)', [
    SettingKeys.apps,
    jsonEncode([listeningApp.toJson()]),
  ]);
  final insert = db.prepare('INSERT INTO requests VALUES (?, ?, ?, ?, ?, ?)');
  for (final request in requests) {
    insert.execute([
      request.originalRequest.id,
      appPubkeyOf(request),
      request.status.name,
      commandOf(request),
      request.date.microsecondsSinceEpoch,
      jsonEncode(version1Json(request)),
    ]);
  }
  insert.close();
  db.execute('COMMIT');
  db.userVersion = 1;
  db.close();
}
