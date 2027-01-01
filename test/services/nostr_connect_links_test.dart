import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/add_privkey/add_privkey_page.dart';
import 'package:peridot/screens/backup_account/backup_account_page.dart';
import 'package:peridot/screens/home/home_tab_page.dart';
import 'package:peridot/services/nostr_connect_links.dart';
import 'package:peridot/services/request_window.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../helpers/fixtures.dart';

const channel = MethodChannel('peridot/links');
const codec = StandardMethodCodec();

final l10n = AppLocalizationsEn();

String link(String name) =>
    'nostrconnect://${'a' * 64}?relay=wss://relay.example.com&secret=abc'
    '&name=$name&url=https://$name.example.com';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late Repository repository;
  late GoRouter router;
  late NostrConnectLinks links;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    repository = testRepository();
    await repository.open(SqliteAppStorage.inMemory());
    final user = Bip340.generateKeyPair();
    repository.usersPubkeys = {user.publicKey};
    repository.bunker.addPrivateKey(user.privateKey);
    router = AppRoutes.createRouter(repository);
    links = NostrConnectLinks(repository, router);
  });

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(490, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepositoryScope(
        repository: repository,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await settle(tester);
  }

  // Closes the page, then lets the timers of the profiles and relays end.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  }

  /// What Linux, Windows and macOS send for a link.
  Future<void> send(String link) => messenger.handlePlatformMessage(
    channel.name,
    codec.encodeMethodCall(MethodCall('open', link)),
    null,
  );

  FilledButton connectButton(WidgetTester tester) =>
      tester.widget(find.widgetWithText(FilledButton, l10n.connect));

  testWidgets('a link that starts Peridot waits for the user to connect', (
    tester,
  ) async {
    await links.listen(['--hidden', link('first')]);
    await pumpApp(tester);

    expect(find.text('first'), findsOneWidget);
    expect(find.text('https://first.example.com'), findsOneWidget);
    expect(find.text(l10n.connectLinkWarning), findsOneWidget);
    expect(repository.bunker.apps, isEmpty);

    expect(connectButton(tester).onPressed, isNotNull);
    await unmount(tester);
  });

  testWidgets('a click meant for the web page does not connect', (
    tester,
  ) async {
    await links.listen([]);
    await pumpApp(tester);
    await send(link('app'));
    await tester.pump();
    await tester.pump();

    expect(connectButton(tester).onPressed, isNull);
    await tester.pump(RequestWindow.lockDuration);
    expect(connectButton(tester).onPressed, isNotNull);
    await unmount(tester);
  });

  testWidgets('a second link replaces the first one', (tester) async {
    await links.listen([]);
    await pumpApp(tester);
    await send(link('first'));
    await settle(tester);
    await send(link('second'));
    await settle(tester);

    expect(find.text('first'), findsNothing);
    expect(find.text('second'), findsOneWidget);
    await unmount(tester);
  });

  for (final (name, open) in <(String, void Function(BuildContext))>[
    (
      'dialog',
      (context) => showDialog<void>(
        context: context,
        builder: (_) => const AlertDialog(content: Text('left open')),
      ),
    ),
    (
      'full screen page, as the QR code scanner',
      (context) => Navigator.of(
        context,
        rootNavigator: true,
      ).push<void>(MaterialPageRoute(builder: (_) => const Text('left open'))),
    ),
  ]) {
    testWidgets('a link closes a $name', (tester) async {
      await links.listen([]);
      await pumpApp(tester);
      open(tester.element(find.byType(HomeTabPage)));
      await settle(tester);
      expect(find.text('left open'), findsOneWidget);

      await send(link('app'));
      await settle(tester);

      expect(find.text('left open'), findsNothing);
      expect(router.state.uri.path, AppRoutes.addApplication);
      expect(find.text('app').hitTestable(), findsOneWidget);
      await unmount(tester);
    });
  }

  testWidgets('a link without a relay stays in the field, to correct', (
    tester,
  ) async {
    final broken = 'nostrconnect://${'a' * 64}?secret=abc';
    await links.listen([broken]);
    await pumpApp(tester);

    expect(find.widgetWithText(TextField, broken), findsOneWidget);
    expect(find.text(l10n.connectLinkWarning), findsNothing);
    await unmount(tester);
  });

  testWidgets('another argument opens nothing', (tester) async {
    await links.listen(['--hidden', 'https://example.com']);
    await pumpApp(tester);

    expect(router.state.uri.path, AppRoutes.applications);
    await unmount(tester);
  });

  testWidgets('macOS gives the links that waited for Dart', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'ready' ? [link('waiting')] : null,
    );
    await links.listen([]);
    debugDefaultTargetPlatformOverride = null;
    await pumpApp(tester);

    expect(find.text('waiting'), findsOneWidget);
    messenger.setMockMethodCallHandler(channel, null);
    await unmount(tester);
  });

  group('without any account', () {
    setUp(() {
      repository
        ..usersPubkeys = {}
        ..update();
    });

    // The storage writes outside of the fake clock.
    Future<void> tapAndWait(WidgetTester tester, Finder button) async {
      await tester.tap(button);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await settle(tester);
    }

    testWidgets('a link waits for the backup of the created account', (
      tester,
    ) async {
      await links.listen([link('first')]);
      await pumpApp(tester);
      expect(find.byType(AddPrivkeyPage), findsOneWidget);

      await tapAndWait(
        tester,
        find.widgetWithText(OutlinedButton, l10n.create),
      );
      expect(find.byType(BackupAccountPage), findsOneWidget);

      await tester.tap(find.text(l10n.later));
      await tester.pump();
      await tester.pump();
      expect(router.state.uri.path, AppRoutes.addApplication);
      expect(find.text('first'), findsOneWidget);
      expect(connectButton(tester).onPressed, isNull);
      await tester.pump(RequestWindow.lockDuration);
      expect(connectButton(tester).onPressed, isNotNull);

      router.go(AppRoutes.applications);
      await settle(tester);
      expect(router.state.uri.path, AppRoutes.applications);
      await unmount(tester);
    });

    testWidgets('the last link waits for the imported account', (tester) async {
      await links.listen([link('first')]);
      await pumpApp(tester);
      await send(link('second'));
      await settle(tester);

      await tester.enterText(
        find.byType(TextField).first,
        Bip340.generateKeyPair().privateKey,
      );
      await tester.pump();
      await tapAndWait(
        tester,
        find.widgetWithText(FilledButton, l10n.importKey),
      );

      expect(find.text('first'), findsNothing);
      expect(find.text('second'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('a link does not leave the page that adds the account', (
      tester,
    ) async {
      await links.listen([]);
      await pumpApp(tester);
      router.go(AppRoutes.firstRestoreBackup);
      await settle(tester);

      await send(link('app'));
      await settle(tester);

      expect(router.state.uri.path, AppRoutes.firstRestoreBackup);
      await unmount(tester);
    });

    testWidgets('a link opened during the backup replaces the one that waits', (
      tester,
    ) async {
      await links.listen([link('first')]);
      await pumpApp(tester);
      await tapAndWait(
        tester,
        find.widgetWithText(OutlinedButton, l10n.create),
      );

      await send(link('second'));
      await settle(tester);
      expect(find.text('second'), findsOneWidget);

      router.go(AppRoutes.applications);
      await settle(tester);
      expect(router.state.uri.path, AppRoutes.applications);
      await unmount(tester);
    });
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
