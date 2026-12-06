import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/storage/app_storage.dart';

BunkerRequest request(
  String id, {
  String appPubkey = 'app1',
  String bunkerPubkey = 'bunker',
  BunkerRequestStatus status = BunkerRequestStatus.pending,
  int minute = 0,
  int? kind,
}) => BunkerRequest(
  originalRequest: Nip46Request(
    id: id,
    command: kind == null ? Nip46Commands.ping : Nip46Commands.signEvent,
    params: [if (kind != null) '{"kind":$kind}'],
    appPubkey: appPubkey,
    bunkerPubkey: bunkerPubkey,
    useNip44: true,
  ),
  status: status,
  date: DateTime(2026, 1, 1, 0, minute),
);

String appIdOf(String appPubkey) => App.idOf(appPubkey, 'bunker');

List<String> idsOf(List<BunkerRequest> requests) => [
  for (final request in requests) request.originalRequest.id,
];

/// What every [AppStorage] must do, run against a new one each time.
void appStorageContract(Future<AppStorage> Function() open) {
  late AppStorage storage;

  setUp(() async => storage = await open());

  tearDown(() => storage.close());

  test('settings come back as written, the last write winning', () async {
    await storage.writeSettings({
      'relays': ['wss://relay.example.com'],
      'lastUsed': {'app1': 1800000000123},
    });
    await storage.writeSettings({'relays': <String>[]});

    expect(await storage.readSettings(), {
      'relays': <String>[],
      'lastUsed': {'app1': 1800000000123},
    });
  });

  test('a request comes back by key, replaced by a later put', () async {
    await storage.putRequest(request('req1'));
    await storage.putRequest(
      request('req1', status: BunkerRequestStatus.processed),
    );

    final stored = await storage.getRequest(request('req1').key);
    expect(stored!.status, BunkerRequestStatus.processed);
    expect(stored.date, DateTime(2026, 1, 1));
    expect(await storage.getRequest('missing'), isNull);
    expect(await storage.countRequests(const RequestQuery()), 1);
  });

  test('an update saves what it makes of the request, if anything', () async {
    await storage.putRequest(request('req1'));

    await storage.updateRequest(
      request('req1').key,
      (stored) => stored!..status = BunkerRequestStatus.blocked,
    );
    await storage.updateRequest(request('req1').key, (_) => null);
    BunkerRequest? missing = request('none');
    await storage.updateRequest('missing', (stored) => missing = stored);

    final updated = await storage.getRequest(request('req1').key);
    expect(updated!.status, BunkerRequestStatus.blocked);
    expect(updated.date, DateTime(2026, 1, 1));
    expect(missing, isNull);
    expect(await storage.countRequests(const RequestQuery()), 1);
  });

  test('two updates of a request run one after the other', () async {
    await storage.putRequest(request('req1'));

    await Future.wait([
      storage.updateRequest(
        request('req1').key,
        (stored) => stored!..status = BunkerRequestStatus.processed,
      ),
      storage.updateRequest(
        request('req1').key,
        (stored) => stored?.status == BunkerRequestStatus.pending
            ? (stored!..decision = RequestDecision.user)
            : null,
      ),
    ]);

    final updated = await storage.getRequest(request('req1').key);
    expect(updated!.status, BunkerRequestStatus.processed);
    expect(updated.decision, isNull);
  });

  test('two apps can send the same request id', () async {
    final first = request('req1', appPubkey: 'app1');
    final second = request('req1', appPubkey: 'app2');
    await storage.putRequest(first);
    await storage.putRequest(second);

    expect(await storage.countRequests(const RequestQuery()), 2);
    expect(
      (await storage.getRequest(first.key))!.originalRequest.appPubkey,
      'app1',
    );
    expect(
      (await storage.getRequest(second.key))!.originalRequest.appPubkey,
      'app2',
    );
  });

  test('two apps can share a client key', () async {
    await storage.putRequest(request('req1'));
    await storage.putRequest(request('req1', bunkerPubkey: 'other'));

    final other = RequestQuery(appId: App.idOf('app1', 'other'));
    expect(await storage.countRequests(other), 1);
    expect(
      (await storage.findRequests(other)).single.originalRequest.bunkerPubkey,
      'other',
    );
  });

  test('app pictures come back as put, until deleted', () async {
    await storage.putAppImage('app1', Uint8List.fromList([1, 2, 3]));
    await storage.putAppImage('app2', Uint8List.fromList([4]));
    await storage.putAppImage('app1', Uint8List.fromList([5, 6]));
    await storage.deleteAppImages(['app2', 'missing']);

    expect(await storage.readAppImages(), {
      'app1': [5, 6],
    });
  });

  group('with requests', () {
    setUp(() async {
      for (final r in [
        request('old', minute: 1),
        request('blocked', minute: 2, status: BunkerRequestStatus.blocked),
        request('other', minute: 3, appPubkey: 'app2'),
        request('note', minute: 4, kind: 1),
        request('reaction', minute: 5, kind: 7),
        request('done', minute: 6, status: BunkerRequestStatus.processed),
      ]) {
        await storage.putRequest(r);
      }
    });

    test('lists them newest first, a page at a time', () async {
      const all = RequestQuery();
      expect(idsOf(await storage.findRequests(all)), [
        'done',
        'reaction',
        'note',
        'other',
        'blocked',
        'old',
      ]);
      expect(idsOf(await storage.findRequests(all, limit: 2)), [
        'done',
        'reaction',
      ]);
      expect(idsOf(await storage.findRequests(all, offset: 2, limit: 2)), [
        'note',
        'other',
      ]);
      expect(await storage.findRequests(all, offset: 6), isEmpty);
    });

    test('filters and counts by app, status and command', () async {
      final app1 = RequestQuery(appId: appIdOf('app1'));
      const pending = RequestQuery(status: BunkerRequestStatus.pending);
      final app1Pending = RequestQuery(
        appId: appIdOf('app1'),
        status: BunkerRequestStatus.pending,
      );
      final notes = RequestQuery(
        appId: appIdOf('app1'),
        status: BunkerRequestStatus.pending,
        command: 'sign_event:1',
      );

      expect(idsOf(await storage.findRequests(app1)), [
        'done',
        'reaction',
        'note',
        'blocked',
        'old',
      ]);
      expect(idsOf(await storage.findRequests(pending)), [
        'reaction',
        'note',
        'other',
        'old',
      ]);
      expect(idsOf(await storage.findRequests(app1Pending, offset: 1)), [
        'note',
        'old',
      ]);
      expect(idsOf(await storage.findRequests(notes)), ['note']);

      expect(await storage.countRequests(const RequestQuery()), 6);
      expect(await storage.countRequests(app1), 5);
      expect(await storage.countRequests(pending), 4);
      expect(await storage.countRequests(app1Pending), 3);
      expect(await storage.countRequests(notes), 1);
    });

    test('deletes by key or by query', () async {
      await storage.deleteRequests([request('old').key, 'missing']);
      expect(await storage.countRequests(const RequestQuery()), 5);

      await storage.deleteRequestsWhere(
        RequestQuery(
          appId: appIdOf('app1'),
          status: BunkerRequestStatus.pending,
        ),
      );
      expect(idsOf(await storage.findRequests(const RequestQuery())), [
        'done',
        'other',
        'blocked',
      ]);

      await storage.deleteRequestsWhere(const RequestQuery());
      expect(await storage.countRequests(const RequestQuery()), 0);
    });
  });
}

/// An app that also takes the requests sent to the key of its account.
final listeningApp = App(
  appPubkey: 'app1',
  bunkerPubkey: 'bunker1',
  userPubkey: 'user1',
  relays: const [],
  listenOnUserPubkey: true,
);

/// A request as version 1 kept it, without its app.
Map<String, dynamic> version1Json(BunkerRequest request) =>
    request.toJson()..remove('appId');

/// What Peridot 1.6 kept, with a request it could not read any more.
final AppData initialData = (
  settings: {
    'user_pubkeys': ['user1'],
  },
  requests: [
    request('kept').toJson(),
    {'originalRequest': 'unreadable'},
    {
      ...request('badEvent').toJson(),
      'originalRequest': {
        ...request('badEvent').originalRequest.toJson(),
        'command': 'sign_event',
        'params': ['not json'],
      },
    },
  ],
);

/// Checks that a storage opened with [initialData] got it.
Future<void> expectInitialData(AppStorage storage) async {
  expect(await storage.readSettings(), {
    'user_pubkeys': ['user1'],
  });
  expect(
    idsOf(await storage.findRequests(const RequestQuery())),
    unorderedEquals(['kept', 'badEvent']),
  );
  expect(
    await storage.countRequests(const RequestQuery(command: 'sign_event')),
    1,
  );
}
