import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/screens/manage_app/app_activity_controller.dart';
import 'package:peridot/screens/manage_app/app_activity_page.dart';
import 'package:peridot/screens/manage_app/widgets/request_list.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';
import 'package:peridot/theme.dart';
import 'package:peridot/widgets/status_chip.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

final l10n = AppLocalizationsEn();
final user = Bip340.generateKeyPair().publicKey;
final alpha = Bip340.generateKeyPair().publicKey;
final alphaId = Nip46Connection.idOf(alpha, 'bunker');

Future<void> putRequests(WidgetTester tester) async {
  final requests = [
    (Nip46Commands.getPublicKey, BunkerRequestStatus.pending),
    (Nip46Commands.nip44Encrypt, BunkerRequestStatus.processed),
    (Nip46Commands.nip44Decrypt, BunkerRequestStatus.blocked),
  ];
  await tester.runAsync(() async {
    for (final (i, (command, status)) in requests.indexed) {
      await repository.requestLog.put(
        bunkerRequest(
          id: 'req$i',
          appPubkey: alpha,
          command: command,
          status: status,
        ),
      );
    }
  });
}

Future<void> pumpPage(
  WidgetTester tester, {
  String? appId,
  ThemeData? theme,
}) async {
  // Tall enough to build every request.
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    testApp(
      AppActivityPage(appId: appId ?? alphaId),
      theme: theme,
      repository: repository,
    ),
  );
  await settleRequests(tester);
}

Future<void> settleRequests(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<List<BunkerRequestStatus>> statusesLeft(WidgetTester tester) async {
  final left = await tester.runAsync(
    () => repository.requestLog.find(RequestQuery(appId: alphaId)),
  );
  return [for (final request in left!) request.status];
}

Future<void> deleteAll(WidgetTester tester, {required int count}) async {
  await tester.tap(find.byTooltip(l10n.deleteAll));
  await tester.pumpAndSettle();
  expect(find.text(l10n.deleteActivityMessage(count)), findsOneWidget);

  await tester.tap(find.widgetWithText(FilledButton, l10n.delete));
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await settleRequests(tester);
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

  testWidgets('shows the answered requests, not the pending ones', (
    tester,
  ) async {
    await putRequests(tester);
    await pumpPage(tester);

    expect(find.text(l10n.permission_nip44_encrypt), findsOneWidget);
    expect(find.text(l10n.permission_nip44_decrypt), findsOneWidget);
    expect(find.text(l10n.permission_get_public_key), findsNothing);
    expect(find.byType(StatusIcon), findsNWidgets(2));
    await drainMetadataRequests(tester);
  });

  testWidgets('filters the blocked requests', (tester) async {
    await putRequests(tester);
    await pumpPage(tester);

    await tester.tap(
      find.descendant(
        of: find.byType(SegmentedButton<ActivityFilter>),
        matching: find.text(l10n.blocked),
      ),
    );
    await settleRequests(tester);

    expect(find.text(l10n.permission_nip44_decrypt), findsOneWidget);
    expect(find.text(l10n.permission_nip44_encrypt), findsNothing);
    expect(find.byType(StatusIcon), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('the filter keeps a margin above the list', (tester) async {
    await putRequests(tester);
    // Desktop density, where the filter is shorter than its bar.
    await pumpPage(
      tester,
      theme: appTheme(Brightness.light)
          .copyWith(visualDensity: VisualDensity.compact),
    );

    final filter = tester.getRect(find.byType(SegmentedButton<ActivityFilter>));
    final bar = tester.getRect(find.byType(AppBar));
    expect(bar.bottom - filter.bottom, greaterThanOrEqualTo(8));
    await drainMetadataRequests(tester);
  });

  testWidgets('reads the next page at the end of the list', (tester) async {
    final now = DateTime.now();
    final count = AppActivityController.pageSize + 5;
    await tester.runAsync(() async {
      for (var i = 0; i < count; i++) {
        await repository.requestLog.put(
          bunkerRequest(
            id: 'req$i',
            appPubkey: alpha,
            status: BunkerRequestStatus.processed,
            date: now.subtract(Duration(minutes: i)),
          ),
        );
      }
    });
    await pumpPage(tester);
    await settleRequests(tester);

    expect(find.byType(AppRequestTile), findsNWidgets(count));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('deleting asks first and keeps pending requests', (tester) async {
    await putRequests(tester);
    await pumpPage(tester);

    await deleteAll(tester, count: 2);

    expect(await statusesLeft(tester), [BunkerRequestStatus.pending]);
    expect(find.text(l10n.noRequests), findsOneWidget);
    expect(find.byTooltip(l10n.deleteAll), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('deleting under a filter keeps the other requests', (
    tester,
  ) async {
    await putRequests(tester);
    await pumpPage(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(SegmentedButton<ActivityFilter>),
        matching: find.text(l10n.blocked),
      ),
    );
    await settleRequests(tester);

    await deleteAll(tester, count: 1);

    expect(
      await statusesLeft(tester),
      unorderedEquals([
        BunkerRequestStatus.pending,
        BunkerRequestStatus.processed,
      ]),
    );
    await drainMetadataRequests(tester);
  });

  testWidgets('an unknown app says it was not found', (tester) async {
    await pumpPage(tester, appId: 'missing');

    expect(find.text(l10n.appNotFound), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  for (final brightness in Brightness.values) {
    testWidgets('is readable in the ${brightness.name} theme', (tester) async {
      final handle = tester.ensureSemantics();
      await putRequests(tester);
      await pumpPage(tester, theme: appTheme(brightness));

      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      handle.dispose();
      await drainMetadataRequests(tester);
    });
  }
}
