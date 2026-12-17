import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/screens/settings/controllers/settings_controller.dart';
import 'package:peridot/screens/settings/default_bunker_relays_view.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../helpers/fixtures.dart';

final l10n = AppLocalizationsEn();

void main() {
  late Repository repository;

  setUpAll(() {
    repository = testRepository();
    SettingsController.to = SettingsController(repository);
  });

  Future<void> show(WidgetTester tester, List<String> relays) async {
    await tester.runAsync(() => repository.open(SqliteAppStorage.inMemory()));
    repository.bunker.defaultBunkerRelays
      ..clear()
      ..addAll(relays);
    await tester.pumpWidget(
      RepositoryScope(
        repository: repository,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: DefaultBunkerRelaysView()),
        ),
      ),
    );
  }

  Finder removeButtonOf(String relay) => find.descendant(
    of: find.ancestor(of: find.text(relay), matching: find.byType(Row)),
    matching: find.byType(IconButton),
  );

  IconButton removeButton(WidgetTester tester, String relay) =>
      tester.widget<IconButton>(removeButtonOf(relay));

  testWidgets('the only relay left cannot be removed', (tester) async {
    await show(tester, ['wss://a.example', 'wss://b.example']);
    expect(find.text(l10n.defaultBunkerRelaysDescription), findsOneWidget);
    for (final relay in ['wss://a.example', 'wss://b.example']) {
      expect(removeButton(tester, relay).onPressed, isNotNull);
      expect(removeButton(tester, relay).tooltip, l10n.removeRelay);
    }

    await tester.tap(removeButtonOf('wss://a.example'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.remove));
    await tester.pumpAndSettle();

    expect(find.text('wss://a.example'), findsNothing);
    final last = removeButton(tester, 'wss://b.example');
    expect(last.onPressed, isNull);
    expect(last.tooltip, l10n.addRelayBeforeRemoving);
  });
}
