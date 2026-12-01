import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/controllers/request_log.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../storage/app_storage_contract.dart';

void main() {
  test('listeners hear of a change once it is stored', () async {
    final log = RequestLog(SqliteAppStorage.inMemory());
    final counts = <int>[];
    log.addListener(
      () async => counts.add(await log.count(const RequestQuery())),
    );

    await log.put(request('req1'));
    await log.put(request('req2'));
    await log.delete(['req1']);
    await log.deleteWhere(const RequestQuery());
    await pumpEventQueue();

    expect(counts, [1, 2, 1, 0]);
  });
}
