import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/request_log.dart';
import 'package:peridot/models/bunker_request.dart';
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
    await log.delete([request('req1').key]);
    await log.deleteWhere(const RequestQuery());
    await pumpEventQueue();

    expect(counts, [1, 2, 1, 0]);
  });

  test('an answer keeps the date the pending request came', () async {
    final log = RequestLog(SqliteAppStorage.inMemory());
    final pending = request('req1', minute: 5);
    await log.put(pending);

    await log.putAnswer((
      request: pending.originalRequest,
      decision: RequestDecision.user,
    ), BunkerRequestStatus.blocked);

    final answered = await log.get(pending.key);
    expect(answered!.status, BunkerRequestStatus.blocked);
    expect(answered.date, pending.date);
    expect(answered.decision, RequestDecision.user);
    expect(answered.answeredAt!.isAfter(pending.date), isTrue);
  });

  test('an automatic answer is dated when it is given', () async {
    final log = RequestLog(SqliteAppStorage.inMemory());
    final before = DateTime.now();

    await log.putAnswer((
      request: request('req1').originalRequest,
      decision: const RequestDecision.authorisationMode(
        AuthorisationMode.fullyTrust,
      ),
    ), BunkerRequestStatus.processed);

    final answered = await log.get(request('req1').key);
    expect(answered!.status, BunkerRequestStatus.processed);
    expect(answered.date.isBefore(before), isFalse);
    expect(
      answered.decision,
      const RequestDecision.authorisationMode(AuthorisationMode.fullyTrust),
    );
  });
}
