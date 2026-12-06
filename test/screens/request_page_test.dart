import 'dart:convert';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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
final user = Bip340.generateKeyPair().publicKey;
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

/// Gives the event of each account in [events] without asking a relay, and
/// says no relay answered for the others. A [MetadataFetcher], to stand for
/// the contact list fetcher too.
class FakeFetcher extends MetadataFetcher {
  final Map<String, Nip01Event> events;

  FakeFetcher(this.events)
    : super(
        reqs: RelayReqs(
          relayManager: RelayManager(
            nostrTransportFactory: webSocketTransportFactory(),
          ),
          eventVerifier: Bip340EventVerifier(),
        ),
        relays: const [],
      );

  @override
  Future<Nip01Event?> fetch(String pubkey) async => events[pubkey];

  @override
  Future<EventLookup> lookup(String pubkey) async =>
      switch (await fetch(pubkey)) {
        final event? => EventFound(event),
        null => const EventUnavailable('no relay answered'),
      };
}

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
late FakeFetcher contactLists;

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
    contactLists = FakeFetcher({
      user: Nip01Event(
        pubkey: user,
        kind: 3,
        tags: [
          ['p', bob],
          ['p', dave],
        ],
        content: '',
      ),
    });
    repository = testRepository(
      metadataFetcher: metadata,
      contactListFetcher: contactLists,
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

    expect(find.text(l10n.profileComparedDescription), findsOneWidget);
    expect(isStruck(tester, 'Alice'), isTrue);
    expect(isStruck(tester, 'Alicia'), isFalse);
    expect(isStruck(tester, 'https://example.com/banner.png'), isTrue);
    expect(isStruck(tester, 'alice@example.com'), isTrue);
    expect(find.text(l10n.fieldErasedWhenSigned), findsNWidgets(2));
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
      metadata.events.remove(user);
      await pumpRequest(
        tester,
        profileRequest({'name': 'Alicia', 'about': ''}),
      );

      expect(find.text(l10n.profileNotCompared), findsOneWidget);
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

    expect(find.text(l10n.profileComparedDescription), findsNothing);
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

    expect(find.text(l10n.addingFollowsCount(1)), findsOneWidget);
    expect(find.text(l10n.removingFollowsCount(1)), findsOneWidget);
    expect(find.text(l10n.tags), findsNothing);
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
    expect(find.text(l10n.noFollowChanges), findsNothing);
    expect(find.text(bob), findsOneWidget);
    expect(find.text(carol), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('a follow list shows its follows as tags when no relay gives the '
      'current one', (tester) async {
    contactLists.events.remove(user);
    await pumpRequest(tester, followsRequest([bob, carol]));

    expect(find.text(l10n.unableToLoadFollows), findsOneWidget);
    expect(find.text(l10n.addingFollowsCount(2)), findsNothing);
    expect(find.text(carol), findsOneWidget);
    await drainMetadataRequests(tester);
  });
}
