@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/indexed_db_app_storage.dart';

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
    await storage.deleteRequests(['kept']);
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
}
