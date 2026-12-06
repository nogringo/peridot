import 'dart:convert';
import 'dart:typed_data';

import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/storage/app_storage.dart';

AppRequest _original(
  String id, {
  required String appPubkey,
  String bunkerPubkey = 'bunker',
  required Nip46Commands command,
  required List<String> params,
}) => AppRequest(
  id: id,
  appId: Nip46Connection.idOf(appPubkey, bunkerPubkey),
  origin: Nip46Origin(
    appPubkey: appPubkey,
    bunkerPubkey: bunkerPubkey,
    useNip44: true,
  ),
  command: command,
  params: params,
);

BunkerRequest request(
  String id, {
  String appPubkey = 'app1',
  String bunkerPubkey = 'bunker',
  BunkerRequestStatus status = BunkerRequestStatus.pending,
  int minute = 0,
  int? kind,
}) => BunkerRequest(
  originalRequest: _original(
    id,
    appPubkey: appPubkey,
    bunkerPubkey: bunkerPubkey,
    command: kind == null ? Nip46Commands.ping : Nip46Commands.signEvent,
    params: [if (kind != null) '{"kind":$kind}'],
  ),
  status: status,
  date: DateTime(2026, 1, 1, 0, minute),
);

const secretText = 'meet me at noon';

/// A request of app1 to encrypt [secretText].
BunkerRequest encryption(String id, BunkerRequestStatus status) =>
    BunkerRequest(
      originalRequest: AppRequest(
        id: id,
        appId: appIdOf('app1'),
        origin: const Nip46Origin(
          appPubkey: 'app1',
          bunkerPubkey: 'bunker',
          useNip44: true,
        ),
        command: Nip46Commands.nip44Encrypt,
        params: ['friend', secretText],
        raw: jsonEncode({
          'id': id,
          'method': 'nip44_encrypt',
          'params': ['friend', secretText],
        }),
      ),
      status: status,
      date: DateTime(2026),
    );

/// An answered request as version 4 kept it, with its text.
Map<String, dynamic> version4Json(BunkerRequest request) => {
  ...request.toJson(),
  'originalRequest': request.originalRequest.toJson(),
};

/// Checks the text that [storage] keeps of each [encryption].
Future<void> expectTexts(
  AppStorage storage,
  Map<BunkerRequest, String> texts,
) async {
  for (final MapEntry(key: request, value: text) in texts.entries) {
    final stored = (await storage.getRequest(request.key))!.originalRequest;
    expect(stored.params, ['friend', text], reason: request.status.name);
    expect(stored.raw, text.isEmpty ? isNull : contains(text));
  }
}

String appPubkeyOf(BunkerRequest request) =>
    (request.originalRequest.origin as Nip46Origin).appPubkey;

String appIdOf(String appPubkey) => Nip46Connection.idOf(appPubkey, 'bunker');

List<String> idsOf(List<BunkerRequest> requests) => [
  for (final request in requests) request.originalRequest.id,
];

/// The account that signs each [signedList].
const testUser =
    '79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798';

/// A request of [appPubkey] that signed a follow list of [follow], which
/// replaced the one that [replacing] signed.
BunkerRequest signedList(
  String id,
  String follow, {
  String appPubkey = 'app1',
  BunkerRequest? replacing,
}) {
  final original = _original(
    id,
    appPubkey: appPubkey,
    command: Nip46Commands.signEvent,
    params: [
      jsonEncode({
        'kind': 3,
        'content': 'list of $follow',
        'tags': [
          ['p', follow],
        ],
        'created_at': 1700000000,
      }),
    ],
  );
  return BunkerRequest(
    originalRequest: original,
    status: BunkerRequestStatus.processed,
    date: DateTime(2026),
    signedId: eventIdOf(original, pubkey: testUser),
    replaced: replacing == null ? null : EventFound(_signedBy(replacing)),
  );
}

Nip01Event _signedBy(BunkerRequest request) => eventToSign(
  request.originalRequest.params.first,
  pubkey: testUser,
).copyWith(sig: 'sig of ${request.signedId}');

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

  test('a text to encrypt stays while the request can be allowed', () async {
    final requests = {
      for (final status in BunkerRequestStatus.values)
        encryption(status.name, status): switch (status) {
          BunkerRequestStatus.pending ||
          BunkerRequestStatus.blocked => secretText,
          BunkerRequestStatus.processed || BunkerRequestStatus.failed => '',
        },
    };
    for (final request in requests.keys) {
      await storage.putRequest(request);
    }

    await expectTexts(storage, requests);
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

  group('the version a request replaced', () {
    final first = signedList('first', 'bob');
    final second = signedList(
      'second',
      'carol',
      appPubkey: 'app2',
      replacing: first,
    );
    final third = signedList('third', 'dave', replacing: second);

    Future<void> expectReplaced(BunkerRequest request) async {
      final stored = await storage.getRequest(request.key);
      expect(
        (stored!.replaced as EventFound).event.toJson(),
        (request.replaced as EventFound).event.toJson(),
      );
    }

    setUp(() async {
      for (final request in [first, second, third]) {
        await storage.putRequest(request);
      }
    });

    test('comes back whole, but not in a list', () async {
      await expectReplaced(second);
      await expectReplaced(third);

      final listed = await storage.findRequests(const RequestQuery());
      expect(listed.map((request) => request.replaced), everyElement(isNull));
    });

    test('stays when its request changes', () async {
      await storage.updateRequest(
        second.key,
        (stored) => stored!..decision = RequestDecision.user,
      );

      await expectReplaced(second);
      await expectReplaced(third);
    });

    test('stays when the request that signed it is deleted', () async {
      await storage.deleteRequests([first.key]);
      await expectReplaced(second);

      await storage.deleteRequests([second.key, 'missing']);
      await expectReplaced(third);
    });

    test('stays when the app that signed it is deleted', () async {
      await storage.deleteRequestsWhere(RequestQuery(appId: appIdOf('app2')));

      await expectReplaced(third);
      expect(await storage.countRequests(const RequestQuery()), 2);
    });

    test('stays when another request takes the id of the one that signed '
        'it', () async {
      final again = signedList('first', 'erin', replacing: first);
      await storage.putRequest(again);

      await expectReplaced(again);
      await expectReplaced(second);
    });

    test('goes with its request, even deleted along with the one that signed '
        'it', () async {
      await storage.deleteRequests([first.key, second.key]);
      expect(await storage.countRequests(const RequestQuery()), 1);
      await expectReplaced(third);

      await storage.deleteRequestsWhere(
        const RequestQuery(status: BunkerRequestStatus.processed),
      );
      expect(await storage.countRequests(const RequestQuery()), 0);
    });
  });

  test('two apps can send the same request id', () async {
    final first = request('req1', appPubkey: 'app1');
    final second = request('req1', appPubkey: 'app2');
    await storage.putRequest(first);
    await storage.putRequest(second);

    expect(await storage.countRequests(const RequestQuery()), 2);
    expect(appPubkeyOf((await storage.getRequest(first.key))!), 'app1');
    expect(appPubkeyOf((await storage.getRequest(second.key))!), 'app2');
  });

  test('two apps can share a client key', () async {
    await storage.putRequest(request('req1'));
    await storage.putRequest(request('req1', bunkerPubkey: 'other'));

    final other = RequestQuery(appId: Nip46Connection.idOf('app1', 'other'));
    expect(await storage.countRequests(other), 1);
    final found = (await storage.findRequests(other)).single;
    expect((found.originalRequest.origin as Nip46Origin).bunkerPubkey, 'other');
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
  connection: Nip46Connection(
    appPubkey: 'app1',
    bunkerPubkey: 'bunker1',
    relays: const [],
    listenOnUserPubkey: true,
  ),
  userPubkey: 'user1',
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
