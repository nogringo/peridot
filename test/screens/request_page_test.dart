import 'dart:convert';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:dostr_nip19/dostr_nip19.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/screens/request/request_page.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

final l10n = AppLocalizationsEn();
final userKeys = Bip340.generateKeyPair();
final user = userKeys.publicKey;
final alpha = Bip340.generateKeyPair().publicKey;
final bob = Bip340.generateKeyPair().publicKey;
final carol = Bip340.generateKeyPair().publicKey;
final dave = Bip340.generateKeyPair().publicKey;

final sentEvent = {
  'kind': 1,
  'content': 'hello',
  'tags': [
    ['t', 'nostr'],
    ['client', 'Some client'],
  ],
  'created_at': 1700000000,
};
final signedEvent = {
  ...sentEvent,
  'tags': [
    ['t', 'nostr'],
  ],
};

BunkerRequest signRequest(BunkerRequestStatus status, Map params) =>
    bunkerRequest(
      id: 'req1',
      appPubkey: alpha,
      status: status,
      command: Nip46Commands.signEvent,
      params: [jsonEncode(params)],
      raw: jsonEncode({
        'id': 'req1',
        'method': 'sign_event',
        'params': [jsonEncode(sentEvent)],
      }),
    );

/// A request to sign [event], received when it is dated unless [date] says.
BunkerRequest eventRequest(
  Map<String, Object> event, {
  BunkerRequestStatus status = BunkerRequestStatus.pending,
  DateTime? date,
}) {
  final createdAt = event['created_at'] as int;
  final json = jsonEncode(event);
  return bunkerRequest(
    id: 'req1',
    appPubkey: alpha,
    status: status,
    command: Nip46Commands.signEvent,
    params: [json],
    raw: jsonEncode({
      'id': 'req1',
      'method': 'sign_event',
      'params': [json],
    }),
    date: date ?? DateTime.fromMillisecondsSinceEpoch(createdAt * 1000),
  );
}

/// A request to sign a kind 0 with [fields] for content.
BunkerRequest profileRequest(
  Map<String, String> fields, {
  BunkerRequestStatus status = BunkerRequestStatus.pending,
  int createdAt = 1700000000,
  DateTime? date,
}) => eventRequest(
  {
    'kind': 0,
    'content': jsonEncode(fields),
    'tags': [],
    'created_at': createdAt,
  },
  status: status,
  date: date,
);

/// A request to sign a kind 3 that follows [follows].
BunkerRequest followsRequest(
  List<String> follows, {
  BunkerRequestStatus status = BunkerRequestStatus.pending,
}) => eventRequest({
  'kind': 3,
  'content': '',
  'tags': [
    for (final pubkey in follows) ['p', pubkey],
  ],
  'created_at': 1700000000,
}, status: status);

Future<void> pumpRequest(WidgetTester tester, BunkerRequest request) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.runAsync(() => repository.requestLog.put(request));
  await tester.pumpWidget(
    testApp(RequestPage(requestKey: request.key), repository: repository),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

bool isStruck(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style?.decoration ==
    TextDecoration.lineThrough;

String idOf(Map event) => eventToSign(jsonEncode(event), pubkey: user).id;

late Repository repository;
late FakeFetcher metadata;

/// The lookup of the version of the account of each kind, and `d` tag when
/// addressable, that the relays hold. No relay answers for the others.
late Map<(int, String?), EventLookup> currentVersions;

/// The kind and the `d` tag of each version looked up.
late List<(int, String?)> lookedUp;

/// A request to sign a [kind] event with [tags] and [content].
BunkerRequest replaceableRequest(
  int kind,
  List<List<String>> tags, {
  String content = '',
}) => eventRequest({
  'kind': kind,
  'content': content,
  'tags': tags,
  'created_at': 1700000000,
});

/// [tags] as the account encrypts them for itself, such as the private items
/// of a NIP-51 list, with NIP-04 when [nip04].
Future<String> encryptForSelf(List<List<String>> tags, {bool nip04 = false}) {
  final signer = const Bip340SignerFactory().create(userKeys.privateKey);
  final plaintext = jsonEncode(tags);
  return nip04
      // ignore: deprecated_member_use
      ? signer.encryptNip04(plaintext: plaintext, recipientPubkey: user)
      : signer.encryptNip44(plaintext: plaintext, recipientPubkey: user);
}

/// A version of the account, dated before the requests unless [createdAt]
/// says.
EventFound versionOf(
  int kind,
  List<List<String>> tags, {
  String content = '',
  int createdAt = 1600000000,
}) => EventFound(
  Nip01Event(
    pubkey: user,
    kind: kind,
    tags: tags,
    content: content,
    createdAt: createdAt,
  ),
);

final currentProfile = {
  'name': 'Alice',
  'display_name': 'Ali',
  'about': 'Hello',
  'banner': 'https://example.com/banner.png',
  'nip05': 'alice@example.com',
  'website': '',
};

void main() {
  setUp(() async {
    metadata = FakeFetcher({
      user: Nip01Event(
        pubkey: user,
        kind: 0,
        content: jsonEncode(currentProfile),
      ),
    });
    currentVersions = {
      (0, null): versionOf(0, [], content: jsonEncode(currentProfile)),
      (3, null): versionOf(3, [
        ['p', bob],
        ['p', dave],
      ]),
    };
    lookedUp = [];
    repository = testRepository(
      metadataFetcher: metadata,
      lookUpCurrentEvent: (kind, pubkey, {dTag, before}) async {
        lookedUp.add((kind, dTag));
        return switch (currentVersions[(kind, dTag)]) {
          final lookup? when pubkey == user => lookup,
          _ => const EventUnavailable('no relay answered'),
        };
      },
    );
    await repository.open(SqliteAppStorage.inMemory());
    repository.usersPubkeys = {user};
    setBunkerApps(repository, [
      app(
        appPubkey: alpha,
        bunkerPubkey: 'bunker',
        userPubkey: user,
        name: 'Alpha',
      ),
    ]);
    repository.bunker.addPrivateKey(userKeys.privateKey);
  });

  testWidgets('a failed request says why, and cannot be allowed again', (
    tester,
  ) async {
    await pumpRequest(
      tester,
      signRequest(BunkerRequestStatus.failed, sentEvent)..error = 'no answer',
    );

    expect(find.text(l10n.failed), findsOneWidget);
    expect(find.text('no answer'), findsOneWidget);
    expect(find.text(l10n.allow), findsNothing);
    expect(find.text(l10n.createRule), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('a pending request its app stopped waiting for says so', (
    tester,
  ) async {
    await pumpRequest(
      tester,
      bunkerRequest(
        id: 'req1',
        appPubkey: alpha,
        date: DateTime.now().subtract(BunkerRequest.nip46Lifetime),
      ),
    );

    expect(find.text(l10n.expired), findsOneWidget);
    expect(find.text(l10n.requestExpiredMessage('Alpha')), findsOneWidget);
    expect(find.text(l10n.allow), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('a recent pending request shows no status', (tester) async {
    await pumpRequest(tester, bunkerRequest(id: 'req1', appPubkey: alpha));

    expect(find.text(l10n.expired), findsNothing);
    expect(find.text(l10n.pending), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('an encrypted text is no longer there once answered', (
    tester,
  ) async {
    await pumpRequest(
      tester,
      bunkerRequest(
        id: 'req1',
        appPubkey: alpha,
        status: BunkerRequestStatus.processed,
        command: Nip46Commands.nip44Encrypt,
        params: [bob, 'meet me at noon'],
      ),
    );

    expect(find.text('meet me at noon'), findsNothing);
    expect(find.text(l10n.textNotKept), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('a request that its rule would allow past its limit says so', (
    tester,
  ) async {
    final bunker = repository.bunker;
    final rule = Rule(
      method: 'sign_event',
      kind: 1,
      quota: (count: 2, period: QuotaPeriod.hour),
    );
    bunker.setRule(app: bunker.apps.single, rule: rule);
    bunker.enableApp(bunker.apps.single);
    await pumpRequest(
      tester,
      signRequest(BunkerRequestStatus.pending, sentEvent),
    );
    expect(find.text(l10n.quotaReachedTitle), findsNothing);

    bunker.restoreRuleUses(bunker.apps.single, rule, [
      DateTime.now(),
      DateTime.now(),
    ]);
    repository.update();
    await tester.pump();

    expect(find.text(l10n.quotaReachedTitle), findsOneWidget);
    expect(find.text(l10n.quotaReachedMessage(2, 'hour')), findsOneWidget);
  });

  testWidgets(
    'a pending request strikes the client tag once the app hides it',
    (tester) async {
      await pumpRequest(
        tester,
        signRequest(BunkerRequestStatus.pending, sentEvent),
      );
      expect(isStruck(tester, 'Some client'), isFalse);
      expect(find.text(l10n.clientTagRemoved), findsNothing);
      expect(find.byTooltip(idOf(sentEvent)), findsOneWidget);

      await tester.tap(find.text(l10n.removeClientTag));
      await tester.pump();

      expect(repository.bunker.apps.single.removeClientTag, isTrue);
      expect(isStruck(tester, 'Some client'), isTrue);
      expect(isStruck(tester, 'nostr'), isFalse);
      expect(find.text(l10n.clientTagRemoved), findsOneWidget);
      expect(find.byTooltip(idOf(signedEvent)), findsOneWidget);
      await drainMetadataRequests(tester);
    },
  );

  testWidgets('an event sent as an object shows too', (tester) async {
    await pumpRequest(
      tester,
      bunkerRequest(
        id: 'req1',
        appPubkey: alpha,
        command: Nip46Commands.signEvent,
        params: [jsonEncode(sentEvent)],
        raw: jsonEncode({
          'id': 'req1',
          'method': 'sign_event',
          'params': [sentEvent],
        }),
      ),
    );

    expect(find.text('hello'), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets(
    'a processed request shows the client tag it was signed without',
    (tester) async {
      await pumpRequest(
        tester,
        signRequest(BunkerRequestStatus.processed, signedEvent),
      );

      expect(isStruck(tester, 'Some client'), isTrue);
      expect(find.text(l10n.clientTagRemoved), findsOneWidget);
      expect(find.text(l10n.removeClientTag), findsNothing);
      expect(find.byTooltip(idOf(signedEvent)), findsOneWidget);
      await drainMetadataRequests(tester);
    },
  );

  testWidgets('a pending profile shows what it changes, the rest folded away', (
    tester,
  ) async {
    await pumpRequest(
      tester,
      profileRequest({
        'name': 'Alicia',
        'display_name': 'Ali',
        'about': 'Hello',
        'banner': '',
        'website': '',
        'lud16': 'alicia@example.com',
      }),
    );

    expect(find.text(l10n.comparedWithCurrentVersion), findsOneWidget);
    expect(isStruck(tester, 'Alice'), isTrue);
    expect(isStruck(tester, 'Alicia'), isFalse);
    expect(isStruck(tester, 'https://example.com/banner.png'), isTrue);
    expect(isStruck(tester, 'alice@example.com'), isTrue);
    expect(find.text(l10n.erasedWhenSigned), findsNWidgets(2));
    expect(isStruck(tester, 'alicia@example.com'), isFalse);
    expect(find.text('Hello'), findsNothing);

    await tester.tap(find.text(l10n.unchangedFields(3)));
    await tester.pump();

    expect(find.text('Hello'), findsOneWidget);
    expect(find.text(l10n.emptyValue), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets(
    'a profile shows its fields when no relay gives the current one',
    (tester) async {
      currentVersions.remove((0, null));
      await pumpRequest(
        tester,
        profileRequest({'name': 'Alicia', 'about': ''}),
      );

      expect(find.text(l10n.currentVersionNotLoaded), findsOneWidget);
      expect(isStruck(tester, 'Alicia'), isFalse);
      expect(find.text(l10n.emptyValue), findsOneWidget);
      await drainMetadataRequests(tester);
    },
  );

  testWidgets('an answered profile shows its fields, empty ones too', (
    tester,
  ) async {
    await pumpRequest(
      tester,
      profileRequest({
        'name': 'Alicia',
        'about': '',
      }, status: BunkerRequestStatus.processed),
    );

    expect(find.text(l10n.comparedWithCurrentVersion), findsNothing);
    expect(find.text('Alicia'), findsOneWidget);
    expect(find.text(l10n.emptyValue), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('an event dated hours before its request says so', (
    tester,
  ) async {
    const createdAt = 1700000000;
    await pumpRequest(
      tester,
      profileRequest(
        {'name': 'Alicia'},
        createdAt: createdAt,
        date: DateTime.fromMillisecondsSinceEpoch(createdAt * 1000)
            .add(const Duration(hours: 2)),
      ),
    );
    expect(find.text(l10n.eventDatedBeforeRequest), findsOneWidget);
    await drainMetadataRequests(tester);

    await pumpRequest(tester, profileRequest({'name': 'Alicia'}));
    expect(find.text(l10n.eventDatedBeforeRequest), findsNothing);
    expect(find.text(l10n.eventDatedAfterRequest), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('the copy button copies the whole id', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpRequest(
      tester,
      signRequest(BunkerRequestStatus.processed, signedEvent),
    );

    await tester.tap(find.byTooltip(l10n.copyEventId));
    await tester.pump();

    expect(copied, idOf(signedEvent));
    expect(find.byIcon(Icons.check), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.byIcon(Icons.check), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('a pending follow list shows the follows it adds and removes', (
    tester,
  ) async {
    await pumpRequest(tester, followsRequest([bob, carol]));

    expect(find.text(l10n.comparedWithCurrentVersion), findsOneWidget);
    expect(find.text(l10n.addingFollowsCount(1)), findsOneWidget);
    expect(find.text(l10n.removingFollowsCount(1)), findsOneWidget);
    expect(find.text(bob), findsNothing);

    await tester.tap(find.text(l10n.unchangedTags(1)));
    await tester.pump();

    expect(find.text(bob), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('an answered follow list shows its follows as tags', (
    tester,
  ) async {
    await pumpRequest(
      tester,
      followsRequest([bob, carol], status: BunkerRequestStatus.processed),
    );

    expect(find.text(l10n.addingFollowsCount(1)), findsNothing);
    expect(find.text(l10n.noChanges), findsNothing);
    expect(find.text(bob), findsOneWidget);
    expect(find.text(carol), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('a pending follow list keeps the version it is compared with', (
    tester,
  ) async {
    final pending = followsRequest([bob, carol]);
    await pumpRequest(tester, pending);

    final kept = await tester.runAsync(
      () => repository.requestLog.get(pending.key),
    );
    expect(kept!.status, BunkerRequestStatus.pending);
    expect(
      (kept.replaced as EventFound).event.id,
      (currentVersions[(3, null)] as EventFound).event.id,
    );
    await drainMetadataRequests(tester);
  });

  testWidgets('a version that relays keep over the event to sign is not kept', (
    tester,
  ) async {
    currentVersions[(3, null)] = versionOf(3, [
      ['p', bob],
    ], createdAt: 1700000060);
    final pending = followsRequest([bob, carol]);
    await pumpRequest(tester, pending);

    expect(find.text(l10n.outdatedEventWarning), findsOneWidget);
    final kept = await tester.runAsync(
      () => repository.requestLog.get(pending.key),
    );
    expect(kept!.replaced, isNull);
    await drainMetadataRequests(tester);
  });

  testWidgets('a signed follow list shows what it changed in the version it '
      'replaced', (tester) async {
    currentVersions.clear();
    await pumpRequest(
      tester,
      followsRequest([bob, carol], status: BunkerRequestStatus.processed)
        ..replaced = versionOf(3, [
          ['p', bob],
          ['p', dave],
        ]),
    );

    expect(lookedUp, isEmpty);
    expect(find.text(l10n.comparedWithReplacedVersion), findsOneWidget);
    expect(find.text(l10n.addingFollowsCount(1)), findsOneWidget);
    expect(find.text(l10n.removingFollowsCount(1)), findsOneWidget);
    expect(find.text(l10n.unchangedTags(1)), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('a signed first version says it created it', (tester) async {
    await pumpRequest(
      tester,
      replaceableRequest(10002, [
          ['r', 'wss://a.example.com'],
        ])
        ..status = BunkerRequestStatus.processed
        ..replaced = const EventNotFound(),
    );

    expect(find.text(l10n.noReplacedVersion), findsOneWidget);
    expect(isStruck(tester, 'wss://a.example.com'), isFalse);
    await drainMetadataRequests(tester);
  });

  testWidgets('a follow list shows its follows as tags when no relay gives the '
      'current one', (tester) async {
    currentVersions.remove((3, null));
    await pumpRequest(tester, followsRequest([bob, carol]));

    expect(find.text(l10n.currentVersionNotLoaded), findsOneWidget);
    expect(find.text(l10n.addingFollowsCount(2)), findsNothing);
    expect(find.text(carol), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('a pending relay list shows the relays it adds, changes and '
      'erases', (tester) async {
    currentVersions[(10002, null)] = versionOf(10002, [
      ['r', 'wss://a.example.com'],
      ['r', 'wss://b.example.com', 'read'],
      ['r', 'wss://c.example.com'],
    ]);
    await pumpRequest(
      tester,
      replaceableRequest(10002, [
        ['r', 'wss://a.example.com'],
        ['r', 'wss://b.example.com'],
        ['r', 'wss://d.example.com'],
      ]),
    );

    expect(find.text(l10n.comparedWithCurrentVersion), findsOneWidget);
    expect(isStruck(tester, 'read'), isTrue);
    expect(find.text('wss://b.example.com'), findsNWidgets(2));
    expect(isStruck(tester, 'wss://c.example.com'), isTrue);
    expect(find.text(l10n.erasedWhenSigned), findsOneWidget);
    expect(isStruck(tester, 'wss://d.example.com'), isFalse);
    expect(find.text('wss://a.example.com'), findsNothing);
    expect(find.text(l10n.unchangedTags(1)), findsOneWidget);
    expect(find.text(l10n.outdatedEventWarning), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('a mute list shows the people it adds and removes', (
    tester,
  ) async {
    currentVersions[(10000, null)] = versionOf(10000, [
      ['p', bob],
      ['t', 'nostr'],
    ]);
    await pumpRequest(
      tester,
      replaceableRequest(10000, [
        ['p', carol],
        ['t', 'nostr'],
        ['word', 'spam'],
      ]),
    );

    expect(find.text(l10n.addingPeopleCount(1)), findsOneWidget);
    expect(find.text(l10n.removingPeopleCount(1)), findsOneWidget);
    expect(find.text(carol), findsNothing);
    expect(isStruck(tester, 'spam'), isFalse);
    expect(find.text(l10n.unchangedTags(1)), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('an addressable event is compared with the version its d tag '
      'names', (tester) async {
    currentVersions[(30023, 'my-article')] = versionOf(30023, [
      ['d', 'my-article'],
      ['title', 'Draft'],
    ], content: 'Old text');
    await pumpRequest(
      tester,
      replaceableRequest(30023, [
        ['d', 'my-article'],
        ['title', 'Final'],
      ], content: 'New text'),
    );

    expect(lookedUp, [(30023, 'my-article')]);
    expect(find.text(l10n.comparedWithCurrentVersion), findsOneWidget);
    expect(isStruck(tester, 'Old text'), isTrue);
    expect(isStruck(tester, 'New text'), isFalse);
    expect(isStruck(tester, 'Draft'), isTrue);
    expect(isStruck(tester, 'Final'), isFalse);
    expect(find.text(l10n.erasedWhenSigned), findsNothing);
    expect(find.text(l10n.unchangedTags(1)), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('a first version says no relay has one, and adds everything', (
    tester,
  ) async {
    currentVersions[(10002, null)] = const EventNotFound();
    await pumpRequest(
      tester,
      replaceableRequest(10002, [
        ['r', 'wss://a.example.com'],
      ]),
    );

    expect(find.text(l10n.noCurrentVersion), findsOneWidget);
    expect(isStruck(tester, 'wss://a.example.com'), isFalse);
    expect(find.text(l10n.noChanges), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('an event that changes nothing says so', (tester) async {
    currentVersions[(10002, null)] = versionOf(10002, [
      ['r', 'wss://a.example.com'],
    ], content: 'same');
    await pumpRequest(
      tester,
      replaceableRequest(10002, [
        ['r', 'wss://a.example.com'],
      ], content: 'same'),
    );

    expect(find.text(l10n.noChanges), findsOneWidget);
    expect(find.text(l10n.unchangedValue), findsOneWidget);
    expect(find.text(l10n.unchangedTags(1)), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('a compared event explains the protected tag it adds', (
    tester,
  ) async {
    currentVersions[(10002, null)] = versionOf(10002, [
      ['r', 'wss://a.example.com'],
    ]);
    await pumpRequest(
      tester,
      replaceableRequest(10002, [
        ['-'],
        ['r', 'wss://a.example.com'],
      ]),
    );

    expect(find.text(l10n.protectedTagNote), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('an app certificate proof has a name and a readable expiry', (
    tester,
  ) async {
    currentVersions[(30509, 'certificate')] = const EventNotFound();
    await pumpRequest(
      tester,
      replaceableRequest(30509, [
        ['d', 'certificate'],
        ['signature', 'P72r'],
        ['expiry', '1861444800'],
      ]),
    );

    expect(
      find.text(l10n.kindWithNumber(l10n.appCertificateProof, 30509)),
      findsOneWidget,
    );
    expect(find.text('1861444800'), findsOneWidget);
    expect(
      find.text(
        DateFormat.yMMMMd('en')
            .add_Hms()
            .format(DateTime.fromMillisecondsSinceEpoch(1861444800 * 1000)),
      ),
      findsOneWidget,
    );
    await drainMetadataRequests(tester);
  });

  testWidgets('an app certificate proof names the key it lets publish', (
    tester,
  ) async {
    currentVersions[(30509, 'certificate')] = const EventNotFound();
    await pumpRequest(
      tester,
      replaceableRequest(30509, [
        ['d', 'certificate'],
        ['signature', 'P72r'],
        ['expiry', '1861444800'],
        ['delegation', carol],
      ]),
    );

    expect(
      find.text(l10n.delegationTagNote(Npub(carol).encode())),
      findsOneWidget,
    );
    expect(find.text(l10n.proofRevocationWarning), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('the revocation of an app certificate proof is warned about', (
    tester,
  ) async {
    currentVersions[(30509, 'certificate')] = versionOf(30509, [
      ['d', 'certificate'],
      ['signature', 'P72r'],
      ['expiry', '1861444800'],
    ]);
    await pumpRequest(
      tester,
      replaceableRequest(30509, [
        ['d', 'certificate'],
        ['revoked', 'key-compromised'],
      ]),
    );

    expect(find.text(l10n.proofRevocationWarning), findsOneWidget);
    expect(find.text(l10n.proofRevocationWarningMessage), findsOneWidget);
    expect(find.text('key-compromised'), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('a long signature is folded until the user asks for it whole', (
    tester,
  ) async {
    final signature = 'P72r' * 86;
    currentVersions[(30509, 'certificate')] = const EventNotFound();
    await pumpRequest(
      tester,
      replaceableRequest(30509, [
        ['d', 'certificate'],
        ['signature', signature],
      ]),
    );

    double lineHeight() => tester.getSize(find.text('certificate')).height;
    expect(tester.getSize(find.text(signature)).height, 2 * lineHeight());

    await tester.ensureVisible(find.text(l10n.seeAll));
    await tester.tap(find.text(l10n.seeAll));
    await tester.pump();

    expect(
      tester.getSize(find.text(signature)).height,
      greaterThan(2 * lineHeight()),
    );
    expect(find.text(l10n.seeAll), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('a long text to read and an event id show whole', (tester) async {
    final summary = 'A summary to read before signing. ' * 20;
    currentVersions[(30023, 'article')] = const EventNotFound();
    await pumpRequest(
      tester,
      replaceableRequest(30023, [
        ['d', 'article'],
        ['summary', summary],
        ['e', 'a' * 64],
      ]),
    );

    expect(tester.widget<Text>(find.text(summary)).maxLines, isNull);
    expect(find.text(l10n.seeAll), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('an event that replaces nothing is not compared', (tester) async {
    await pumpRequest(
      tester,
      signRequest(BunkerRequestStatus.pending, sentEvent),
    );

    expect(lookedUp, isEmpty);
    expect(find.text(l10n.comparedWithCurrentVersion), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('a mute list shows what it changes in its private items, '
      'decrypted', (tester) async {
    final before = await encryptForSelf([
      ['p', bob],
      ['word', 'spam'],
    ]);
    final after = await encryptForSelf([
      ['p', carol],
      ['word', 'spam'],
      ['t', 'politics'],
    ]);
    currentVersions[(10000, null)] = versionOf(10000, [], content: before);
    await pumpRequest(tester, replaceableRequest(10000, [], content: after));

    expect(find.text(l10n.decryptedContent), findsOneWidget);
    expect(find.text(l10n.comparedWithCurrentVersion), findsOneWidget);
    expect(find.text(l10n.addingPeopleCount(1)), findsOneWidget);
    expect(find.text(l10n.removingPeopleCount(1)), findsOneWidget);
    expect(isStruck(tester, 'politics'), isFalse);
    expect(find.text(l10n.unchangedTags(1)), findsOneWidget);
    expect(find.text(after), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('private items encrypted with NIP-04 are compared with those '
      'of NIP-44', (tester) async {
    final before = await encryptForSelf([
      ['t', 'nostr'],
    ], nip04: true);
    final after = await encryptForSelf([
      ['t', 'nostr'],
      ['t', 'zaps'],
    ]);
    currentVersions[(10015, null)] = versionOf(10015, [], content: before);
    await pumpRequest(tester, replaceableRequest(10015, [], content: after));

    expect(find.text(l10n.decryptedContent), findsOneWidget);
    expect(isStruck(tester, 'zaps'), isFalse);
    expect(find.text('nostr'), findsNothing);
    expect(find.text(l10n.unchangedTags(1)), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('an answered list shows its private items decrypted', (
    tester,
  ) async {
    final content = await encryptForSelf([
      ['word', 'spam'],
    ]);
    await pumpRequest(
      tester,
      eventRequest({
        'kind': 10000,
        'content': content,
        'tags': [],
        'created_at': 1700000000,
      }, status: BunkerRequestStatus.processed),
    );

    expect(lookedUp, isEmpty);
    expect(find.text(l10n.decryptedContent), findsOneWidget);
    expect(find.text('spam'), findsOneWidget);
    expect(find.text(content), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('a list whose current items cannot be decrypted compares the '
      'encrypted texts', (tester) async {
    final after = await encryptForSelf([
      ['word', 'spam'],
    ]);
    currentVersions[(10000, null)] = versionOf(
      10000,
      [],
      content: 'not a ciphertext',
    );
    await pumpRequest(tester, replaceableRequest(10000, [], content: after));

    expect(find.text(l10n.content), findsOneWidget);
    expect(find.text(l10n.decryptedContent), findsNothing);
    expect(isStruck(tester, 'not a ciphertext'), isTrue);
    expect(find.text(after), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('an event dated before the current version warns that relays '
      'keep that one', (tester) async {
    const currentDate = 1700000060;
    currentVersions[(10002, null)] = versionOf(10002, [
      ['r', 'wss://a.example.com'],
    ], createdAt: currentDate);
    await pumpRequest(
      tester,
      replaceableRequest(10002, [
        ['r', 'wss://b.example.com'],
      ]),
    );

    expect(find.text(l10n.outdatedEventWarning), findsOneWidget);
    expect(
      find.text(
        l10n.outdatedEventWarningMessage(
          DateFormat.yMMMMd('en')
              .add_Hms()
              .format(DateTime.fromMillisecondsSinceEpoch(currentDate * 1000)),
        ),
      ),
      findsOneWidget,
    );
    expect(isStruck(tester, 'wss://a.example.com'), isTrue);
    await drainMetadataRequests(tester);
  });

  testWidgets('in the same second, relays keep the version with the lower id', (
    tester,
  ) async {
    final tags = [
      ['r', 'wss://b.example.com'],
    ];
    final newId = idOf({
      'kind': 10002,
      'content': '',
      'tags': tags,
      'created_at': 1700000000,
    });

    /// A current version in the same second, whose id is lower than the new
    /// one when [isLower].
    EventFound sameSecond({required bool isLower}) {
      for (var i = 0; ; i++) {
        final version = versionOf(10002, [
          ['r', 'wss://a.example.com/$i'],
        ], createdAt: 1700000000);
        if ((version.event.id.compareTo(newId) < 0) == isLower) return version;
      }
    }

    currentVersions[(10002, null)] = sameSecond(isLower: true);
    await pumpRequest(tester, replaceableRequest(10002, tags));
    expect(find.text(l10n.outdatedEventWarning), findsOneWidget);
    await drainMetadataRequests(tester);

    currentVersions[(10002, null)] = sameSecond(isLower: false);
    await pumpRequest(tester, replaceableRequest(10002, tags));
    expect(find.text(l10n.outdatedEventWarning), findsNothing);
    await drainMetadataRequests(tester);
  });
}
