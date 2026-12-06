import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';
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

  group('the version a request replaces', () {
    final version = EventFound(
      Nip01Event(pubkey: 'user1', kind: 3, content: '', createdAt: 1600000000),
    );

    AnsweredRequest answerTo(BunkerRequest request) =>
        (request: request.originalRequest, decision: RequestDecision.user);

    test('stays with the request once signed', () async {
      final log = RequestLog(SqliteAppStorage.inMemory());
      final pending = request('req1', kind: 3);
      await log.put(pending);

      await log.keepReplaced(pending.key, version);
      await log.putAnswer(answerTo(pending), BunkerRequestStatus.processed);

      final signed = await log.get(pending.key);
      expect(signed!.status, BunkerRequestStatus.processed);
      expect((signed.replaced as EventFound).event.id, version.event.id);
    });

    test('goes once the request is refused', () async {
      final log = RequestLog(SqliteAppStorage.inMemory());
      final pending = request('req1', kind: 3);
      await log.put(pending);

      await log.keepReplaced(pending.key, version);
      await log.putAnswer(answerTo(pending), BunkerRequestStatus.blocked);

      expect((await log.get(pending.key))!.replaced, isNull);
    });

    test('of a signed request is the first one found', () async {
      final log = RequestLog(SqliteAppStorage.inMemory());
      final signed = request(
        'req1',
        kind: 3,
        status: BunkerRequestStatus.processed,
      );
      await log.put(signed);

      await log.keepReplaced(signed.key, version);
      await log.keepReplaced(
        signed.key,
        const EventNotFound(),
        overwrite: true,
      );

      final kept = await log.get(signed.key);
      expect(kept!.status, BunkerRequestStatus.processed);
      expect((kept.replaced as EventFound).event.id, version.event.id);
    });

    test('of a waiting request changes only to overwrite it', () async {
      final log = RequestLog(SqliteAppStorage.inMemory());
      final pending = request('req1', kind: 3);
      await log.put(pending);
      Future<EventLookup?> kept() async =>
          (await log.get(pending.key))!.replaced;

      await log.keepReplaced(pending.key, version);
      await log.keepReplaced(pending.key, const EventNotFound());
      expect(await kept(), isA<EventFound>());

      await log.keepReplaced(
        pending.key,
        const EventNotFound(),
        overwrite: true,
      );
      expect(await kept(), isA<EventNotFound>());
    });

    test(
      'does not pass to a request that takes the id of a signed one',
      () async {
        final log = RequestLog(SqliteAppStorage.inMemory());
        final signed = request(
          'req1',
          kind: 3,
          status: BunkerRequestStatus.processed,
        );
        await log.put(signed..replaced = version);

        await log.putAnswer(answerTo(signed), BunkerRequestStatus.processed);

        final again = await log.get(signed.key);
        expect(again!.replaced, isNull);
        expect(again.date, isNot(signed.date));
      },
    );

    test('is not kept for a refused request', () async {
      final log = RequestLog(SqliteAppStorage.inMemory());
      final refused = request(
        'req1',
        kind: 3,
        status: BunkerRequestStatus.blocked,
      );
      await log.put(refused);

      await log.keepReplaced(refused.key, version);

      expect((await log.get(refused.key))!.replaced, isNull);
    });

    test(
      'kept as the answer comes never makes the request wait again',
      () async {
        final log = RequestLog(SqliteAppStorage.inMemory());
        final pending = request('req1', kind: 3);
        await log.put(pending);

        await Future.wait([
          log.putAnswer(answerTo(pending), BunkerRequestStatus.processed),
          log.keepReplaced(pending.key, version),
        ]);

        final answered = await log.get(pending.key);
        expect(answered!.status, BunkerRequestStatus.processed);
      },
    );
  });

  test('a signed request keeps the id of its event, once dated', () async {
    final log = RequestLog(SqliteAppStorage.inMemory());
    final dated = signedList('dated', 'bob');
    final undated = request('undated', kind: 3);

    for (final BunkerRequest(:originalRequest) in [dated, undated]) {
      await log.putAnswer(
        (request: originalRequest, decision: RequestDecision.user),
        BunkerRequestStatus.processed,
        userPubkey: testUser,
      );
    }

    expect(dated.signedId, isNotNull);
    expect((await log.get(dated.key))!.signedId, dated.signedId);
    expect((await log.get(undated.key))!.signedId, isNull);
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
