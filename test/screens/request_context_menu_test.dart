import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/screens/home/destinations/logs_view.dart';
import 'package:peridot/screens/home/destinations/requests_view.dart';
import 'package:peridot/screens/home/home_controller.dart';
import 'package:peridot/screens/manage_app/app_activity_page.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

final l10n = AppLocalizationsEn();
final user = Bip340.generateKeyPair().publicKey;
final alpha = Bip340.generateKeyPair().publicKey;

BunkerRequest request(BunkerRequestStatus status) =>
    bunkerRequest(id: 'req1', appPubkey: alpha, status: status);

Future<void> putRequest(WidgetTester tester, BunkerRequest request) =>
    tester.runAsync(() => repository.requestLog.put(request));

Future<List<BunkerRequest>> storedRequests(WidgetTester tester) async =>
    (await tester.runAsync(
      () => repository.requestLog.find(const RequestQuery()),
    ))!;

Future<void> rightClickRequest(WidgetTester tester) async {
  await tester.tap(find.text(l10n.permission_ping), buttons: kSecondaryButton);
  await tester.pumpAndSettle();
}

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

  testWidgets('a right click on an answered request deletes it', (
    tester,
  ) async {
    final answered = request(BunkerRequestStatus.processed);
    await putRequest(tester, answered);
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: LogsView(
            controller: HomeController(repository)..logs = [answered],
          ),
        ),
        repository: repository,
      ),
    );

    await rightClickRequest(tester);
    expect(find.text(l10n.reject), findsNothing);
    await tester.tap(find.text(l10n.delete));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));

    expect(await storedRequests(tester), isEmpty);
    await drainMetadataRequests(tester);
  });

  testWidgets('a right click on a pending request rejects it', (tester) async {
    final pending = request(BunkerRequestStatus.pending);
    final rejected = <String>[];
    final subscription = repository.bunker.blockedRequestsStream.listen(
      (answered) => rejected.add(answered.request.id),
    );
    addTearDown(subscription.cancel);
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: RequestsView(
            controller: HomeController(repository)..pendingRequests = [pending],
          ),
        ),
        repository: repository,
      ),
    );

    await rightClickRequest(tester);
    expect(find.text(l10n.delete), findsNothing);
    await tester.tap(find.text(l10n.reject));
    await tester.pumpAndSettle();

    expect(rejected, ['req1']);
    await drainMetadataRequests(tester);
  });

  testWidgets('screen readers open the action from the labeled tile', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final answered = request(BunkerRequestStatus.processed);
    await tester.pumpWidget(
      testApp(
        Scaffold(
          body: LogsView(
            controller: HomeController(repository)..logs = [answered],
          ),
        ),
        repository: repository,
      ),
    );

    final tile = tester.getSemantics(find.text(l10n.permission_ping));
    expect(tile.label, contains(l10n.permission_ping));
    expect(tile, isSemantics(hasTapAction: true, hasLongPressAction: true));
    tile.owner!.performAction(tile.id, SemanticsAction.longPress);
    await tester.pumpAndSettle();

    expect(find.text(l10n.delete), findsOneWidget);
    handle.dispose();
    await drainMetadataRequests(tester);
  });

  testWidgets('a long press in the activity of an app opens the same action', (
    tester,
  ) async {
    await putRequest(tester, request(BunkerRequestStatus.blocked));
    await tester.pumpWidget(
      testApp(
        AppActivityPage(appId: Nip46Connection.idOf(alpha, 'bunker')),
        repository: repository,
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tester.longPress(find.text(l10n.permission_ping));
    await tester.pumpAndSettle();

    expect(find.text(l10n.delete), findsOneWidget);
    await drainMetadataRequests(tester);
  });
}
