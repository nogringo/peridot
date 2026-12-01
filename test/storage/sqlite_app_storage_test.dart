import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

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
      await storage.deleteRequests(['kept']);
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
  });
}
