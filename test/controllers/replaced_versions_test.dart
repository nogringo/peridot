import 'dart:async';
import 'dart:convert';

import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/replaced_versions.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../helpers/fixtures.dart';

void main() {
  final version = EventFound(
    Nip01Event(pubkey: 'user', kind: 3, content: '', createdAt: 1600000000),
  );

  late Repository repository;
  late ReplacedVersions versions;

  /// What each lookup asked for, and the answer it waits for.
  late List<({int kind, String? dTag, int? before})> asked;
  late Completer<EventLookup> answer;

  Nip46Request signRequest(Map<String, Object?> event) => nip46Request(
    id: 'req1',
    appPubkey: 'app1',
    command: Nip46Commands.signEvent,
    params: [jsonEncode(event)],
  );

  Future<void> logAnswer(Nip46Request request, BunkerRequestStatus status) =>
      repository.requestLog.putAnswer((
        request: request,
        decision: RequestDecision.user,
      ), status);

  Future<EventLookup?> replacedOf(Nip46Request request) async =>
      (await repository.requestLog.get(request.key))?.replaced;

  void setRule(RuleAction action) {
    final bunker = repository.bunker;
    bunker.setRule(
      app: bunker.apps.single,
      rule: Rule(method: 'sign_event', action: action),
    );
  }

  setUp(() async {
    asked = [];
    answer = Completer();
    repository = testRepository();
    await repository.open(SqliteAppStorage.inMemory());
    setBunkerApps(repository, [
      app(appPubkey: 'app1', bunkerPubkey: 'bunker', userPubkey: 'user'),
    ]);
    repository.bunker.enableApp(repository.bunker.apps.single);
    versions = ReplacedVersions(repository.bunker, repository.requestLog, (
      kind,
      pubkey, {
      dTag,
      before,
    }) {
      expect(pubkey, 'user');
      asked.add((kind: kind, dTag: dTag, before: before));
      return answer.future;
    });
  });

  test('a request a rule signs keeps the version found after it', () async {
    setRule(RuleAction.allow);
    final request = signRequest({
      'kind': 3,
      'content': '',
      'tags': [],
      'created_at': 1700000000,
    });

    final done = versions.received(request);
    expect(asked, [(kind: 3, dTag: null, before: 1700000000)]);
    await logAnswer(request, BunkerRequestStatus.processed);
    versions.logged(request.key);
    answer.complete(version);
    await done;

    expect(
      (await replacedOf(request) as EventFound).event.id,
      version.event.id,
    );
  });

  test('a version found first waits for the request to be logged', () async {
    final request = signRequest({'kind': 3, 'created_at': 1700000000});

    final done = versions.received(request);
    answer.complete(version);
    await pumpEventQueue();
    expect(await replacedOf(request), isNull);

    await logAnswer(request, BunkerRequestStatus.processed);
    versions.logged(request.key);
    await done;

    expect(await replacedOf(request), isA<EventFound>());
  });

  test('an addressable event looks up its d tag, and without a date the '
      'versions before it came', () async {
    final before = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final request = signRequest({
      'kind': 30078,
      'tags': [
        ['d', 'settings'],
      ],
    });

    answer.complete(const EventUnavailable('no relay answered'));
    await versions.received(request);

    expect(asked.single.kind, 30078);
    expect(asked.single.dTag, 'settings');
    expect(asked.single.before, greaterThanOrEqualTo(before));
  });

  test('nothing is looked up for other requests', () async {
    await versions.received(signRequest({'kind': 1, 'content': 'hello'}));
    await versions.received(nip46Request(id: 'ping', appPubkey: 'app1'));
    await versions.received(
      nip46Request(
        id: 'broken',
        appPubkey: 'app1',
        command: Nip46Commands.signEvent,
        params: ['{}'],
      ),
    );
    setRule(RuleAction.reject);
    await versions.received(signRequest({'kind': 3}));

    expect(asked, isEmpty);
  });
}
