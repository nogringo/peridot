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
import 'package:peridot/screens/manage_app/widgets/request_list.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';
import 'package:peridot/theme.dart';
import 'package:peridot/widgets/profile.dart';
import 'package:peridot/widgets/status_chip.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

final l10n = AppLocalizationsEn();
final user = Bip340.generateKeyPair().publicKey;
final alpha = Bip340.generateKeyPair().publicKey;

App alphaApp() => repository.bunker.apps.single;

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

Future<void> pumpPage(WidgetTester tester, {ThemeData? theme}) async {
  // Tall enough for the list to build every section.
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    testApp(
      ManageAppPage(appId: Nip46Connection.idOf(alpha, 'bunker')),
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

  test('an app that shares its client key keeps its own requests', () async {
    setBunkerApps(repository, [
      ...repository.bunker.apps,
      app(appPubkey: alpha, bunkerPubkey: 'other', userPubkey: user),
    ]);
    for (final bunkerPubkey in ['bunker', 'other']) {
      await repository.requestLog.put(
        bunkerRequest(id: 'same', appPubkey: alpha, bunkerPubkey: bunkerPubkey),
      );
    }

    final controller = ManageAppController(
      repository,
      Nip46Connection.idOf(alpha, 'other'),
    );
    addTearDown(controller.dispose);
    await pumpEventQueue();

    expect(controller.app!.nip46.bunkerPubkey, 'other');
    expect(controller.pendingCount, 1);
    expect(
      controller.pendingRequests.single.originalRequest.nip46.bunkerPubkey,
      'other',
    );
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

  testWidgets('deleting the last rule says there are none', (tester) async {
    await pumpPage(tester);
    expect(find.text(l10n.permission_ping), findsOneWidget);

    await tester.tap(find.byTooltip(l10n.deleteRule));
    await tester.pump();

    expect(alphaApp().rules, isEmpty);
    expect(find.text(l10n.permission_ping), findsNothing);
    expect(find.text(l10n.noRules), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  Future<void> chooseAllowEverything(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.allowEverything));
    await tester.pumpAndSettle();
    expect(find.text(l10n.allowEverythingConfirmTitle), findsOneWidget);
  }

  testWidgets('allowing everything adds a rule for each request', (
    tester,
  ) async {
    // As loadApp does, but from the test body: its fake async zone gets the events.
    final changes = repository.bunker.changes.listen(
      (_) => repository.update(),
    );
    addTearDown(changes.cancel);
    await pumpPage(tester);
    await chooseAllowEverything(tester);

    await tester.tap(find.widgetWithText(FilledButton, l10n.allowEverything));
    await tester.pumpAndSettle();

    expect(alphaApp().missingRules(allowEverythingRules), isEmpty);
    expect(alphaApp().rules.first, Rule(method: 'ping'));
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text(l10n.allowEverything), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('allowing everything can be cancelled', (tester) async {
    await pumpPage(tester);
    await chooseAllowEverything(tester);

    await tester.tap(find.text(l10n.cancel));
    await tester.pumpAndSettle();

    expect(alphaApp().rules, [Rule(method: 'ping')]);
    await drainMetadataRequests(tester);
  });

  testWidgets('editing a rule changes its action and keeps its place', (
    tester,
  ) async {
    repository.bunker.setRule(
      app: alphaApp(),
      rule: Rule(method: 'sign_event', kind: 1),
    );
    await pumpPage(tester);

    await tester.tap(find.text(l10n.permission_ping));
    await tester.pumpAndSettle();
    expect(find.text(l10n.editRule), findsOneWidget);

    await tester.tap(find.text(l10n.reject));
    await tester.tap(find.text(l10n.save));
    await tester.pumpAndSettle();

    expect(alphaApp().rules, [
      Rule(method: 'ping', action: RuleAction.reject),
      Rule(method: 'sign_event', kind: 1),
    ]);
    expect(find.bySemanticsLabel(RegExp(l10n.reject)), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('a rule can last an hour and limit what it allows', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.tap(find.text(l10n.permission_ping));
    await tester.pumpAndSettle();

    await tester.tap(find.text(l10n.rulePermanent));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.durationHours(1)).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.ruleQuota));
    await tester.pumpAndSettle();
    // an edited rule does not come back after its own end
    expect(
      find.text(l10n.ruleEndAsks(l10n.ruleFor(l10n.durationHours(1)))),
      findsOneWidget,
    );

    final count = find.widgetWithText(TextField, l10n.ruleQuotaCount);
    ButtonStyleButton saveButton() => tester.widget(
      find.ancestor(
        of: find.text(l10n.save),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    await tester.enterText(count, '0');
    await tester.pump();
    expect(find.text(l10n.ruleQuotaInvalid), findsOneWidget);
    expect(saveButton().enabled, isFalse);

    await tester.enterText(count, '5');
    await tester.tap(find.byType(DropdownMenu<QuotaPeriod>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.quotaPeriod('minute')).last);
    await tester.pumpAndSettle();
    expect(find.text(l10n.ruleQuotaSummary(5, 'minute')), findsOneWidget);
    await tester.tap(find.text(l10n.save));
    await tester.pumpAndSettle();

    final rule = alphaApp().rules.single;
    expect(rule.quota, (count: 5, period: QuotaPeriod.minute));
    expect(rule.replaced, isNull);
    expect(
      rule.expiresAt!.difference(DateTime.now()).inMinutes,
      inInclusiveRange(59, 60),
    );
    final end = DateFormat.MMMd('en').add_jm().format(rule.expiresAt!);
    expect(find.text(l10n.ruleEndAsks(l10n.ruleUntil(end))), findsOneWidget);
    expect(find.text(l10n.ruleQuotaUses(5, 0, 'minute')), findsOneWidget);

    // ends the timer of the bunker
    repository.bunker.removeRule(app: alphaApp(), rule: rule);
    await drainMetadataRequests(tester);
  });

  testWidgets('a rule with an end says which rule decides after it', (
    tester,
  ) async {
    final end = DateTime.now().add(const Duration(hours: 1));
    repository.bunker.setRule(
      app: alphaApp(),
      rule: Rule(method: 'ping', action: RuleAction.reject, expiresAt: end),
    );
    await pumpPage(tester);

    final date = DateFormat.MMMd('en').add_jm().format(end);
    expect(
      find.text(l10n.ruleEndAllows(l10n.ruleUntil(date), l10n.permission_ping)),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip(l10n.deleteRule));
    await tester.pump();
    expect(alphaApp().rules, [Rule(method: 'ping')]);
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

  testWidgets('the activity shows the newest requests and links to all', (
    tester,
  ) async {
    final now = DateTime.now();
    await tester.runAsync(() async {
      for (var i = 0; i < 7; i++) {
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

    expect(find.byType(AppRequestTile), findsNWidgets(5));
    expect(find.text(l10n.seeAll), findsOneWidget);
    expect(find.text(l10n.showMore), findsNothing);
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
        await repository.requestLog.put(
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
