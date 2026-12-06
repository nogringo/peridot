import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/screens/manage_app/manage_app_page.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

final l10n = AppLocalizationsEn();
final user = Bip340.generateKeyPair().publicKey;
final named = Bip340.generateKeyPair().publicKey;
final unnamed = Bip340.generateKeyPair().publicKey;

String? nameOf(String appPubkey) => repository.bunker.apps
    .firstWhere((a) => a.nip46.appPubkey == appPubkey)
    .name;

Future<void> pumpManageApp(WidgetTester tester, String appPubkey) async {
  // As loadApp does, but from the test body: its fake async zone gets the events.
  final changes = repository.bunker.changes.listen((_) => repository.update());
  addTearDown(changes.cancel);
  await tester.pumpWidget(
    testApp(
      ManageAppPage(appId: Nip46Connection.idOf(appPubkey, 'bunker')),
      repository: repository,
    ),
  );
  await tester.pump();
}

Future<void> openRenameDialog(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.more_vert));
  await tester.pumpAndSettle();
  await tester.tap(find.text(l10n.rename));
  await tester.pumpAndSettle();
}

FilledButton saveButton(WidgetTester tester) =>
    tester.widget(find.widgetWithText(FilledButton, l10n.save));

late Repository repository;

void main() {
  setUp(() async {
    repository = testRepository();
    await repository.open(SqliteAppStorage.inMemory());
    repository.usersPubkeys = {user};
    setBunkerApps(repository, [
      app(
        appPubkey: named,
        bunkerPubkey: 'bunker',
        userPubkey: user,
        name: 'Alpha',
      ),
      app(appPubkey: unnamed, bunkerPubkey: 'bunker', userPubkey: user),
    ]);
  });

  testWidgets('renames the app from the title bar menu', (tester) async {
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
