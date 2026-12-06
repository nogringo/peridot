import 'dart:convert';

import 'package:dostr_bip340/dostr_bip340.dart';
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

void main() {
  setUp(() async {
    repository = testRepository();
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
      expect(find.text(idOf(sentEvent)), findsOneWidget);

      await tester.tap(find.text(l10n.removeClientTag));
      await tester.pump();

      expect(repository.bunker.apps.single.removeClientTag, isTrue);
      expect(isStruck(tester, 'Some client'), isTrue);
      expect(isStruck(tester, 'nostr'), isFalse);
      expect(find.text(l10n.clientTagRemoved), findsOneWidget);
      expect(find.text(idOf(signedEvent)), findsOneWidget);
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
      expect(find.text(idOf(signedEvent)), findsOneWidget);
      await drainMetadataRequests(tester);
    },
  );
}
