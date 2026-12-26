import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/backup_account/backup_account_page.dart';
import 'package:peridot/screens/home/home_shell.dart';
import 'package:peridot/screens/home/widgets/waiting_requests_banner.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/screens/manage_app/app_activity_page.dart';
import 'package:peridot/screens/manage_app/manage_app_page.dart';
import 'package:peridot/screens/manage_app/widgets/request_list.dart';
import 'package:peridot/screens/request/request_page.dart';
import 'package:peridot/screens/settings/controllers/settings_controller.dart';
import 'package:peridot/screens/settings/settings_page.dart';
import 'package:peridot/services/notification_service.dart';
import 'package:peridot/services/update_checker.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';
import 'package:peridot/widgets/profile.dart' show shortNpub;
import 'package:toastification/toastification.dart';

import '../helpers/fixtures.dart';

final l10n = AppLocalizationsEn();
final user = Bip340.generateKeyPair().publicKey;
final appPubkey = Bip340.generateKeyPair().publicKey;
final bunkerPubkey = Bip340.generateKeyPair().publicKey;
final appId = Nip46Connection.idOf(appPubkey, bunkerPubkey);

final req1 = bunkerRequest(
  id: 'req1',
  appPubkey: appPubkey,
  bunkerPubkey: bunkerPubkey,
);

/// One for the file, as the app has one: [SettingsController.to] keeps it.
late Repository repository;
late GoRouter router;

void main() {
  setUpAll(() {
    repository = testRepository();
    router = AppRoutes.createRouter(repository);
    SettingsController.to = SettingsController(repository);
    NotificationService.to = NotificationService();
  });

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await repository.open(SqliteAppStorage.inMemory());
    repository
      ..usersPubkeys = {user}
      ..accountNames.clear()
      ..update();
    setBunkerApps(repository, [
      app(appPubkey: appPubkey, bunkerPubkey: bunkerPubkey, userPubkey: user),
    ]);
  });

  Future<void> pumpRouter(
    WidgetTester tester, {
    required Size size,
    required String location,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => repository.requestLog.put(req1));
    router.go(location);
    await tester.pumpWidget(
      RepositoryScope(
        repository: repository,
        child: ToastificationWrapper(
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      ),
    );
    await settle(tester);
  }

  // NPicture and NName query metadata from relays, and each query keeps a 5 s timeout timer.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  }

  group('small screen', () {
    const size = Size(400, 800);

    testWidgets('keeps the add app button at the bottom right', (tester) async {
      await pumpRouter(tester, size: size, location: AppRoutes.applications);

      expect(find.byTooltip(l10n.addAnApp), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      await unmount(tester);
    });

    testWidgets('without apps, the empty list offers to add one', (
      tester,
    ) async {
      setBunkerApps(repository, []);
      await pumpRouter(tester, size: size, location: AppRoutes.applications);

      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.widgetWithText(FilledButton, l10n.addAnApp), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('the top bar shows the brand on every tab', (tester) async {
      for (final location in AppRoutes.tabs) {
        await pumpRouter(tester, size: size, location: location);
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text(l10n.appBrandName),
          ),
          findsOneWidget,
        );
      }
      await unmount(tester);
    });

    testWidgets('shows the bottom bar on a tab root only', (tester) async {
      await pumpRouter(tester, size: size, location: AppRoutes.requests);
      expect(find.byType(NavigationBar), findsOneWidget);

      router.go(AppRoutes.pendingRequest(req1.key));
      await settle(tester);
      expect(find.byType(RequestPage), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);

      await tester.tap(find.byType(BackButton));
      await settle(tester);
      expect(find.byType(RequestPage), findsNothing);
      expect(find.byType(NavigationBar), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('the activity of an app opens from its page and goes back', (
      tester,
    ) async {
      final answered = bunkerRequest(
        id: 'answered',
        appPubkey: appPubkey,
        bunkerPubkey: bunkerPubkey,
        status: BunkerRequestStatus.processed,
      );
      await tester.runAsync(() => repository.requestLog.put(answered));
      // Tall enough to show the activity at the end of the app page.
      await pumpRouter(
        tester,
        size: const Size(400, 2400),
        location: AppRoutes.manageApp(appId),
      );

      await tester.tap(find.text(l10n.seeAll));
      await settle(tester);
      expect(find.byType(AppActivityPage), findsOneWidget);

      await tester.tap(find.byType(AppRequestTile));
      await settle(tester);
      expect(
        router.state.uri.path,
        AppRoutes.appActivityRequest(appId, answered.key),
      );

      await tester.tap(find.byType(BackButton));
      await settle(tester);
      expect(find.byType(AppActivityPage), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await settle(tester);
      expect(router.state.uri.path, AppRoutes.manageApp(appId));
      await unmount(tester);
    });

    testWidgets('a request opened over another one replaces it', (
      tester,
    ) async {
      final other = bunkerRequest(
        id: 'other',
        appPubkey: appPubkey,
        bunkerPubkey: bunkerPubkey,
      );
      await tester.runAsync(() => repository.requestLog.put(other));
      await pumpRouter(
        tester,
        size: size,
        location: AppRoutes.pendingRequest(req1.key),
      );

      router.go(AppRoutes.pendingRequest(other.key));
      await settle(tester);

      final state = tester.state(find.byType(RequestPage));
      expect((state as dynamic).c.request.key, other.key);
      await unmount(tester);
    });

    testWidgets('settings go back to the last tab', (tester) async {
      await pumpRouter(tester, size: size, location: AppRoutes.logs);

      await tester.tap(find.byTooltip(l10n.settings));
      await settle(tester);
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);

      await tester.tap(find.byType(BackButton));
      await settle(tester);
      expect(router.state.uri.path, AppRoutes.logs);
      await unmount(tester);
    });
  });

  testWidgets('the settings show the version of the pubspec', (tester) async {
    final version = RegExp(
      r'^version: ([^+\s]+)',
      multiLine: true,
    ).firstMatch(File('pubspec.yaml').readAsStringSync())!.group(1);
    await pumpRouter(
      tester,
      size: const Size(400, 3000),
      location: AppRoutes.settings,
    );

    expect(find.text('Peridot $version'), findsOneWidget);
    await unmount(tester);
  });

  for (final (name, size) in [
    ('small', const Size(400, 800)),
    ('wide', const Size(800, 800)),
    ('extra wide', const Size(1200, 800)),
  ]) {
    testWidgets('a new version shows from the home on a $name screen', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final checker = UpdateChecker();
      UpdateChecker.to = checker;
      addTearDown(() => UpdateChecker.to = null);
      await pumpRouter(tester, size: size, location: AppRoutes.applications);
      final notice = l10n.newVersionAvailable('1.11.0');
      expect(find.bySemanticsLabel(RegExp(notice)), findsNothing);

      checker.newVersion.value = '1.11.0';
      await tester.pump();
      await tester.tap(find.bySemanticsLabel(RegExp(notice)));
      await settle(tester);

      expect(find.text(notice).hitTestable(), findsOneWidget);
      expect(find.text(l10n.download).hitTestable(), findsOneWidget);
      semantics.dispose();
      await unmount(tester);
    });
  }

  testWidgets('the settings turn the update check off', (tester) async {
    final checker = UpdateChecker()..newVersion.value = '1.11.0';
    UpdateChecker.to = checker;
    addTearDown(() => UpdateChecker.to = null);
    await pumpRouter(
      tester,
      size: const Size(400, 3000),
      location: AppRoutes.settings,
    );

    await tester.tap(find.text(l10n.checkForUpdates));
    await settle(tester);

    expect(checker.isEnabled.value, isFalse);
    expect(find.text(l10n.newVersionAvailable('1.11.0')), findsNothing);
    await unmount(tester);
  });

  Future<void> rename(WidgetTester tester, String name) async {
    final dialog = find.byType(AlertDialog);
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      name,
    );
    await tester.tap(
      find.descendant(of: dialog, matching: find.text(l10n.save)),
    );
    await settle(tester);
  }

  testWidgets('the settings rename an account, and give its name back', (
    tester,
  ) async {
    await pumpRouter(
      tester,
      size: const Size(400, 3000),
      location: AppRoutes.settings,
    );
    Future<void> openDialog() async {
      await tester.tap(find.byIcon(Icons.more_vert));
      await settle(tester);
      await tester.tap(find.text(l10n.rename));
      await settle(tester);
      expect(find.text(l10n.accountNameHelp), findsOneWidget);
    }

    await openDialog();
    await rename(tester, 'Work');
    expect(find.text('Work'), findsOneWidget);
    expect(find.text(shortNpub(user)), findsNothing);

    await openDialog();
    expect(find.widgetWithText(TextField, 'Work'), findsOneWidget);
    await rename(tester, '');
    expect(repository.accountNames, isEmpty);
    expect(find.text(shortNpub(user)), findsOneWidget);
    await unmount(tester);
  });

  group('a created account', () {
    const size = Size(400, 1200);

    Future<void> createAccount(WidgetTester tester, String location) async {
      await pumpRouter(tester, size: size, location: location);
      await tester.tap(find.widgetWithText(OutlinedButton, l10n.create));
      // The storage writes outside of the fake clock.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await settle(tester);
    }

    for (final location in [
      AppRoutes.addPrivkey,
      AppRoutes.settingsAddPrivkey,
    ]) {
      testWidgets('is offered a backup from $location', (tester) async {
        await createAccount(tester, location);

        final created = repository.usersPubkeys.difference({user}).single;
        expect(router.state.uri.path, '$location/backup/$created');
        expect(find.text(l10n.newAccountBackupMessage), findsOneWidget);
        expect(find.byType(BackButton), findsNothing);

        await tester.tap(find.text(l10n.later));
        await settle(tester);
        expect(router.state.uri.path, AppRoutes.applications);
        await unmount(tester);
      });

      testWidgets('goes back to the applications from $location', (
        tester,
      ) async {
        await createAccount(tester, location);
        expect(find.byType(BackupAccountPage), findsOneWidget);

        await tester.binding.handlePopRoute();
        await settle(tester);

        expect(router.state.uri.path, AppRoutes.applications);
        await unmount(tester);
      });
    }

    testWidgets('can get a name', (tester) async {
      await createAccount(tester, AppRoutes.addPrivkey);
      final created = repository.usersPubkeys.difference({user}).single;

      await tester.tap(find.byTooltip(l10n.rename));
      await settle(tester);
      await rename(tester, ' Work ');

      expect(repository.accountNames, {created: 'Work'});
      expect(find.text('Work'), findsOneWidget);
      expect(find.text(shortNpub(created)), findsNothing);
      await unmount(tester);
    });

    testWidgets('can show the password of its backup', (tester) async {
      await createAccount(tester, AppRoutes.addPrivkey);
      bool isObscured() =>
          tester.widget<TextField>(find.byType(TextField)).obscureText;
      expect(isObscured(), isTrue);

      await tester.tap(find.byTooltip(l10n.showPassword));
      await tester.pump();
      expect(isObscured(), isFalse);

      await tester.tap(find.byTooltip(l10n.hidePassword));
      await tester.pump();
      expect(isObscured(), isTrue);
      await unmount(tester);
    });

    testWidgets('can continue once its backup is copied', (tester) async {
      const channel = MethodChannel('peridot/nip55');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (_) async => null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      await createAccount(tester, AppRoutes.addPrivkey);
      expect(find.text(l10n.continueButton), findsNothing);

      await tester.tap(find.text(l10n.copyUnencryptedVersion));
      await settle(tester);

      expect(find.text(l10n.later), findsNothing);
      await tester.tap(find.text(l10n.continueButton));
      await settle(tester);
      expect(router.state.uri.path, AppRoutes.applications);
      await unmount(tester);
    });
  });

  group('large screen', () {
    const size = Size(1200, 800);

    testWidgets('the collapsed rail offers to add an app from any tab', (
      tester,
    ) async {
      await pumpRouter(
        tester,
        size: const Size(800, 800),
        location: AppRoutes.logs,
      );

      expect(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.byTooltip(l10n.addAnApp),
        ),
        findsOneWidget,
      );
      await unmount(tester);
    });

    testWidgets('pins the rail to the left and caps the width of the list and '
        'of the banner', (tester) async {
      await pumpRouter(
        tester,
        size: const Size(1920, 1080),
        location: AppRoutes.applications,
      );

      expect(tester.getTopLeft(find.byType(NavigationRail)).dx, 0);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.byType(FloatingActionButton),
        ),
        findsOneWidget,
      );
      expect(find.byType(WaitingRequestsBanner), findsOneWidget);
      for (final tile in find.byType(ListTile).evaluate()) {
        expect(tile.size!.width, lessThanOrEqualTo(homeTabMaxWidth));
      }
      await unmount(tester);
    });

    testWidgets('keeps the rail next to a detail page', (tester) async {
      await pumpRouter(
        tester,
        size: size,
        location: AppRoutes.manageApp(appId),
      );

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(ManageAppPage), findsOneWidget);
      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(rail.selectedIndex, 0);
      await unmount(tester);
    });

    testWidgets('each tab keeps its own page stack', (tester) async {
      await pumpRouter(
        tester,
        size: size,
        location: AppRoutes.loggedRequest(req1.key),
      );
      expect(find.byType(RequestPage), findsOneWidget);

      await tester.tap(find.text(l10n.applications));
      await settle(tester);
      expect(find.byType(RequestPage), findsNothing);

      await tester.tap(find.text(l10n.logs));
      await settle(tester);
      expect(find.byType(RequestPage), findsOneWidget);
      expect(router.state.uri.path, AppRoutes.loggedRequest(req1.key));
      await unmount(tester);
    });
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
