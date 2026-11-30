import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/manage_app/manage_app_page.dart';
import 'package:sembast/sembast_memory.dart';

import '../helpers/fixtures.dart';

final l10n = AppLocalizationsEn();
final user = Bip340.generateKeyPair().publicKey;
final named = Bip340.generateKeyPair().publicKey;
final unnamed = Bip340.generateKeyPair().publicKey;

String? nameOf(String appPubkey) =>
    Repository.bunker.apps.firstWhere((a) => a.appPubkey == appPubkey).name;

Future<void> pumpManageApp(WidgetTester tester, String appPubkey) async {
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: AppRoutes.navigatorKey,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: ManageAppPage(appPubkey: appPubkey),
    ),
  );
  await tester.pump();
}

// ProfilePicture and ProfileName start metadata lookups, which keep timers.
Future<void> drainMetadataRequests(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 6));
}

Future<void> openRenameDialog(WidgetTester tester) async {
  await tester.tap(find.byTooltip(l10n.rename));
  await tester.pumpAndSettle();
}

FilledButton saveButton(WidgetTester tester) =>
    tester.widget(find.widgetWithText(FilledButton, l10n.save));

void main() {
  var dbCount = 0;

  setUpAll(() {
    setUpRepositoryDependencies();
    Repository.to = Repository();
  });

  setUp(() async {
    Repository.to.db = await databaseFactoryMemory.openDatabase(
      'rename_${dbCount++}',
    );
    Repository.to.usersPubkeys = {user};
    setBunkerApps([
      app(
        appPubkey: named,
        bunkerPubkey: 'bunker',
        userPubkey: user,
        name: 'Alpha',
      ),
      app(appPubkey: unnamed, bunkerPubkey: 'bunker', userPubkey: user),
    ]);
  });

  tearDown(() => Repository.to.db.close());

  testWidgets('renames the app from the title bar', (tester) async {
    await pumpManageApp(tester, named);
    await openRenameDialog(tester);

    await tester.enterText(find.byType(TextField), '  Coracle  ');
    await tester.tap(find.text(l10n.save));
    await tester.pumpAndSettle();

    expect(nameOf(named), 'Coracle');
    expect(find.text('Coracle'), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('cancel keeps the old name', (tester) async {
    await pumpManageApp(tester, named);
    await openRenameDialog(tester);

    await tester.enterText(find.byType(TextField), 'Coracle');
    await tester.tap(find.text(l10n.cancel));
    await tester.pumpAndSettle();

    expect(nameOf(named), 'Alpha');
    expect(find.text('Alpha'), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('an unnamed app starts from an empty field', (tester) async {
    await pumpManageApp(tester, unnamed);
    expect(find.text(l10n.unnamedApp), findsOneWidget);
    await openRenameDialog(tester);

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, isEmpty);
    expect(saveButton(tester).onPressed, isNull);

    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    expect(saveButton(tester).onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'Primal');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(nameOf(unnamed), 'Primal');
    await drainMetadataRequests(tester);
  });
}
