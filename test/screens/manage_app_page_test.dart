import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_nip19/dostr_nip19.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/screens/manage_app/manage_app_controller.dart';
import 'package:peridot/screens/manage_app/manage_app_page.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';
import 'package:peridot/theme.dart';
import 'package:peridot/widgets/profile.dart';
import 'package:peridot/widgets/status_chip.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

final l10n = AppLocalizationsEn();
final user = Bip340.generateKeyPair().publicKey;
final alpha = Bip340.generateKeyPair().publicKey;

App alphaApp() => Repository.bunker.apps.single;

Future<void> putRequests(WidgetTester tester) async {
  final requests = [
    (Nip46Commands.getPublicKey, BunkerRequestStatus.pending),
    (Nip46Commands.nip44Encrypt, BunkerRequestStatus.processed),
    (Nip46Commands.nip44Decrypt, BunkerRequestStatus.blocked),
  ];
  await tester.runAsync(() async {
    for (final (i, (command, status)) in requests.indexed) {
      await Repository.to.requestLog.put(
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

Future<void> pumpPage(WidgetTester tester, {ThemeData? theme}) async {
  // Tall enough for the list to build every section.
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    testApp(ManageAppPage(appPubkey: alpha), theme: theme),
  );
  await settleRequests(tester);
}

Future<void> settleRequests(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(() {
    setUpRepositoryDependencies();
    Repository.to = Repository();
  });

  setUp(() async {
    await Repository.to.open(SqliteAppStorage.inMemory());
    Repository.to.usersPubkeys = {user};
    setBunkerApps([
      app(
        appPubkey: alpha,
        bunkerPubkey: 'bunker',
        userPubkey: user,
        name: 'Alpha',
      ),
    ]);
  });

  testWidgets('the title bar menu keeps away from the window edge', (
    tester,
  ) async {
    await pumpPage(tester);
    tester.view.physicalSize = const Size(375, 800);
    await tester.pump();

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();

    final delete = find.ancestor(
      of: find.text(l10n.delete),
      matching: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
    );
    expect(tester.getRect(delete).right, lessThanOrEqualTo(375 - 8));
    await drainMetadataRequests(tester);
  });

  testWidgets('a disabled app offers to enable it', (tester) async {
    await pumpPage(tester);
    expect(find.text(l10n.appDisabledTitle), findsOneWidget);

    await tester.tap(find.text(l10n.enableApp));
    await tester.pump();

    expect(alphaApp().isEnabled, isTrue);
    expect(find.text(l10n.appDisabledTitle), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('shows the account of the app, not the key of the app', (
    tester,
  ) async {
    await pumpPage(tester);

    expect(find.text(shortNpub(user)), findsOneWidget);
    expect(find.text(Npub(alpha).encode()), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('forgetting a permission lets the trust level decide', (
    tester,
  ) async {
    await pumpPage(tester);
    expect(find.text(l10n.permission_ping), findsOneWidget);

    await tester.tap(find.byTooltip(l10n.forgetPermission));
    await tester.pump();

    expect(alphaApp().permissions, isEmpty);
    expect(find.text(l10n.permission_ping), findsNothing);
    expect(find.text(l10n.noPermissionsSet), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('a new app has no activity', (tester) async {
    await pumpPage(tester);

    expect(find.text(l10n.activity), findsNothing);
    expect(find.text(l10n.pendingRequestsCount(1)), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('pending requests come apart from the activity', (tester) async {
    await putRequests(tester);
    await pumpPage(tester);

    expect(find.text(l10n.pendingRequestsCount(1)), findsOneWidget);
    expect(find.text(l10n.permission_get_public_key), findsOneWidget);
    expect(find.text(l10n.permission_nip44_encrypt), findsOneWidget);
    expect(find.text(l10n.permission_nip44_decrypt), findsOneWidget);
    expect(find.byType(StatusChip), findsNothing);
    expect(find.byType(StatusIcon), findsNWidgets(2));
    await drainMetadataRequests(tester);
  });

  testWidgets('the activity shows its time under the header of its day', (
    tester,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 9, 30, 15);
    final older = DateTime(2020, 1, 2, 8);
    await tester.runAsync(() async {
      for (final (id, date) in [('today', today), ('older', older)]) {
        await Repository.to.requestLog.put(
          bunkerRequest(
            id: id,
            appPubkey: alpha,
            status: BunkerRequestStatus.processed,
            date: date,
          ),
        );
      }
    });
    await pumpPage(tester);

    expect(find.text(l10n.today), findsOneWidget);
    expect(find.text('January 2, 2020'), findsOneWidget);
    expect(find.text(DateFormat.Hms('en').format(today)), findsOneWidget);
    expect(find.text(DateFormat.Hms('en').format(older)), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('the activity filters the blocked requests', (tester) async {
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

  testWidgets('deleting the activity asks first and keeps pending requests', (
    tester,
  ) async {
    await putRequests(tester);
    await pumpPage(tester);

    await tester.tap(find.byTooltip(l10n.deleteAll));
    await tester.pumpAndSettle();
    expect(find.text(l10n.deleteActivityMessage(2)), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, l10n.delete));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await settleRequests(tester);

    final left = await tester.runAsync(
      () => Repository.to.requestLog.find(RequestQuery(appPubkey: alpha)),
    );
    expect(left!.map((request) => request.status), [
      BunkerRequestStatus.pending,
    ]);
    expect(find.text(l10n.activity), findsNothing);
    expect(find.text(l10n.pendingRequestsCount(1)), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('the connection details unfold the key and the relays', (
    tester,
  ) async {
    await pumpPage(tester);
    expect(find.text('wss://relay.example.com'), findsNothing);

    await tester.tap(find.text(l10n.connectionDetails));
    await tester.pumpAndSettle();

    expect(find.text(Npub(alpha).encode()), findsOneWidget);
    expect(find.text('wss://relay.example.com'), findsOneWidget);
    expect(find.text(l10n.previousRelays), findsNothing);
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
