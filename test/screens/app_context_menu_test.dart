import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nostr_bunker/nostr_bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/screens/home/destinations/applications_view.dart';
import 'package:peridot/screens/home/home_controller.dart';
import 'package:sembast/sembast_memory.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

final l10n = AppLocalizationsEn();
final user = Bip340.generateKeyPair().publicKey;
final alpha = Bip340.generateKeyPair().publicKey;

App? findApp(String appPubkey) =>
    Repository.bunker.apps.where((a) => a.appPubkey == appPubkey).firstOrNull;

Future<void> pumpApplications(WidgetTester tester) async {
  final controller = HomeController()
    ..appsWithRequests = HomeController.getSortedApps([]);
  await tester.pumpWidget(
    testApp(Scaffold(body: ApplicationsView(controller: controller))),
  );
}

Future<void> rightClick(WidgetTester tester, String text) async {
  await tester.tap(find.text(text), buttons: kSecondaryButton);
  await tester.pumpAndSettle();
}

void main() {
  var dbCount = 0;

  setUpAll(() {
    setUpRepositoryDependencies();
    Repository.to = Repository();
  });

  setUp(() async {
    Repository.to.db = await databaseFactoryMemory.openDatabase(
      'context_menu_${dbCount++}',
    );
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

  tearDown(() => Repository.to.db.close());

  testWidgets('a disabled app says so in the list', (tester) async {
    Repository.bunker.enableApp(findApp(alpha)!);
    await pumpApplications(tester);
    expect(find.text(l10n.appDisabled), findsNothing);

    Repository.bunker.disableApp(findApp(alpha)!);
    await pumpApplications(tester);
    expect(find.text(l10n.appDisabled), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('a right click opens the app actions', (tester) async {
    Repository.bunker.enableApp(findApp(alpha)!);
    await pumpApplications(tester);
    expect(find.text(l10n.rename), findsNothing);

    await rightClick(tester, 'Alpha');

    expect(find.text(l10n.rename), findsOneWidget);
    expect(find.text(l10n.disableApp), findsOneWidget);
    expect(find.text(l10n.delete), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('a long press opens the same actions', (tester) async {
    await pumpApplications(tester);

    await tester.longPress(find.text('Alpha'));
    await tester.pumpAndSettle();

    expect(find.text(l10n.rename), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('renames the app', (tester) async {
    await pumpApplications(tester);
    await rightClick(tester, 'Alpha');

    await tester.tap(find.text(l10n.rename));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Coracle');
    await tester.tap(find.text(l10n.save));
    await tester.pumpAndSettle();

    expect(findApp(alpha)!.name, 'Coracle');
    await drainMetadataRequests(tester);
  });

  testWidgets('disables the app', (tester) async {
    Repository.bunker.enableApp(findApp(alpha)!);
    await pumpApplications(tester);
    await rightClick(tester, 'Alpha');

    await tester.tap(find.text(l10n.disableApp));
    await tester.pumpAndSettle();

    expect(findApp(alpha)!.isEnabled, isFalse);
    await drainMetadataRequests(tester);
  });

  testWidgets('enables a disabled app', (tester) async {
    Repository.bunker.disableApp(findApp(alpha)!);
    await pumpApplications(tester);
    await rightClick(tester, 'Alpha');

    await tester.tap(find.text(l10n.enableApp));
    await tester.pumpAndSettle();

    expect(findApp(alpha)!.isEnabled, isTrue);
    await drainMetadataRequests(tester);
  });

  testWidgets('deletes the app after confirmation', (tester) async {
    await pumpApplications(tester);
    await rightClick(tester, 'Alpha');

    await tester.tap(find.text(l10n.delete));
    await tester.pumpAndSettle();
    expect(find.text(l10n.deleteApplicationConfirm('Alpha')), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, l10n.delete));
    await tester.pumpAndSettle();

    expect(findApp(alpha), isNull);
    await drainMetadataRequests(tester);
  });
}
