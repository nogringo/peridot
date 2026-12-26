import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/screens/home/destinations/applications_view.dart';
import 'package:peridot/screens/home/home_controller.dart';
import 'package:peridot/screens/home/home_shell.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';
import 'package:peridot/widgets/profile.dart' show shortNpub;

import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

final l10n = AppLocalizationsEn();
final first = Bip340.generateKeyPair().publicKey;
final second = Bip340.generateKeyPair().publicKey;

Finder menuItem(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
);

// As wide as the list gets, so the filter ends the header by the edge.
Future<void> pumpApplications(
  WidgetTester tester, {
  double width = homeTabMaxWidth,
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = HomeController(repository);
  controller.appsWithRequests = controller.getSortedApps();
  await tester.pumpWidget(
    testApp(
      Scaffold(body: ApplicationsView(controller: controller)),
      repository: repository,
    ),
  );
}

Future<void> openFilter(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.arrow_drop_down));
  await tester.pumpAndSettle();
}

late Repository repository;

void main() {
  setUp(() async {
    repository = testRepository();
    await repository.open(SqliteAppStorage.inMemory());
    repository.usersPubkeys = {first, second};
    setBunkerApps(repository, [
      app(
        appPubkey: 'app1',
        bunkerPubkey: 'bunker',
        userPubkey: first,
      ).copyWith(name: 'Alpha'),
      app(
        appPubkey: 'app2',
        bunkerPubkey: 'bunker',
        userPubkey: second,
      ).copyWith(name: 'Beta'),
    ]);
  });

  testWidgets('the menu keeps away from the window edge', (tester) async {
    await pumpApplications(tester);
    await openFilter(tester);

    final item = tester.getRect(menuItem(shortNpub(second)));
    expect(item.right, lessThanOrEqualTo(homeTabMaxWidth - 8));
    await drainMetadataRequests(tester);
  });

  testWidgets('the filter stays in view on a narrow window', (tester) async {
    await pumpApplications(tester, width: 360);

    final button = tester.getRect(find.byType(TextButton).last);
    expect(button.right, lessThanOrEqualTo(360 - 8));
    expect(find.text(l10n.allAccounts), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('shows the apps of the checked account', (tester) async {
    await pumpApplications(tester);
    await openFilter(tester);

    await tester.tap(find.text(shortNpub(second)));
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsNothing);
    expect(find.text('Beta'), findsOneWidget);

    await openFilter(tester);
    bool isChecked(String label) =>
        tester.widget<CheckedPopupMenuItem<String>>(menuItem(label)).checked;
    expect(isChecked(l10n.allAccounts), isFalse);
    expect(isChecked(shortNpub(second)), isTrue);

    await tester.tap(find.text(l10n.allAccounts).last);
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('shows the names given to the accounts', (tester) async {
    await repository.renameAccount(second, 'Work');
    await pumpApplications(tester);
    await openFilter(tester);
    expect(find.text(shortNpub(first)), findsOneWidget);

    await tester.tap(find.text('Work'));
    await tester.pumpAndSettle();

    expect(find.text('Work'), findsOneWidget);
    expect(find.text('Beta'), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('a long name leaves room for the sort buttons', (tester) async {
    await repository.renameAccount(second, 'A very long name ' * 10);
    await pumpApplications(tester, width: 420);
    await openFilter(tester);
    await tester.tap(find.textContaining('A very long name'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text(l10n.sortByName).hitTestable(), findsOneWidget);
    await drainMetadataRequests(tester);
  });

  testWidgets('an account without apps says so', (tester) async {
    final third = Bip340.generateKeyPair().publicKey;
    repository.usersPubkeys = {first, second, third};
    await pumpApplications(tester);
    await openFilter(tester);

    await tester.tap(find.text(shortNpub(third)));
    await tester.pumpAndSettle();
    expect(find.text(l10n.noAppsForThisAccount), findsOneWidget);
    expect(find.text(l10n.noApplicationsConnected), findsNothing);
    await drainMetadataRequests(tester);
  });

  testWidgets('closing the menu keeps the filter', (tester) async {
    await pumpApplications(tester);
    await openFilter(tester);
    await tester.tap(find.text(shortNpub(second)));
    await tester.pumpAndSettle();

    await openFilter(tester);
    await tester.tapAt(const Offset(10, 700));
    await tester.pumpAndSettle();

    expect(find.text('Alpha'), findsNothing);
    expect(find.text('Beta'), findsOneWidget);
    await drainMetadataRequests(tester);
  });
}
