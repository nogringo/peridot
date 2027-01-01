import 'dart:async';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/request/request_page.dart';
import 'package:peridot/screens/settings/controllers/settings_controller.dart';
import 'package:peridot/screens/settings/settings_page.dart';
import 'package:peridot/services/nostr_connect_links.dart';
import 'package:peridot/services/notification_service.dart';
import 'package:peridot/services/request_window.dart';
import 'package:peridot/services/tray_service.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../helpers/fixtures.dart';

final l10n = AppLocalizationsEn();
final userKeys = Bip340.generateKeyPair();
final user = userKeys.publicKey;
final appPubkey = Bip340.generateKeyPair().publicKey;
final bunkerPubkey = Bip340.generateKeyPair().publicKey;

final req1 = pending('req1');
final req2 = pending('req2');

BunkerRequest pending(String id, {DateTime? date}) => bunkerRequest(
  id: id,
  appPubkey: appPubkey,
  bunkerPubkey: bunkerPubkey,
  date: date,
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
      ..update();
    setBunkerApps(repository, [
      app(
        appPubkey: appPubkey,
        bunkerPubkey: bunkerPubkey,
        userPubkey: user,
        name: 'Alpha',
      ),
    ]);
  });

  Future<RequestWindow> pumpApp(
    WidgetTester tester,
    String location, {
    TrayService? tray,
  }) async {
    router.go(location);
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
    return RequestWindow.to = await RequestWindow(
      repository: repository,
      router: router,
      tray: tray ?? FakeTray(),
    ).init();
  }

  Future<void> arrive(
    WidgetTester tester,
    RequestWindow window,
    BunkerRequest request,
  ) async {
    await repository.requestLog.put(request);
    window.show(request);
    await settle(tester);
  }

  Future<void> answer(WidgetTester tester, BunkerRequest request) async {
    await repository.requestLog.put(
      BunkerRequest(
        originalRequest: request.originalRequest,
        status: BunkerRequestStatus.processed,
      ),
    );
    await settle(tester);
  }

  // NPicture and NName query metadata from relays, and each query keeps a 5 s timeout timer.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  }

  String location() => router.state.uri.path;

  testWidgets('opens a request that comes on another page, and goes back '
      'once it is answered', (tester) async {
    final window = await pumpApp(tester, AppRoutes.logs);

    await arrive(tester, window, req1);
    expect(location(), AppRoutes.pendingRequest(req1.key));
    expect(find.byType(RequestPage), findsOneWidget);

    await answer(tester, req1);
    expect(location(), AppRoutes.logs);
    await unmount(tester);
  });

  testWidgets('leaves the request the user reads', (tester) async {
    await repository.requestLog.put(req1);
    final window = await pumpApp(tester, AppRoutes.pendingRequest(req1.key));

    await arrive(tester, window, req2);
    expect(location(), AppRoutes.pendingRequest(req1.key));
    await unmount(tester);
  });

  testWidgets('goes back once every request is answered', (tester) async {
    final window = await pumpApp(tester, AppRoutes.logs);
    await arrive(tester, window, req1);
    await arrive(tester, window, req2);
    expect(location(), AppRoutes.pendingRequest(req1.key));

    await answer(tester, req1);
    expect(location(), AppRoutes.pendingRequest(req1.key));

    await answer(tester, req2);
    expect(location(), AppRoutes.logs);
    await unmount(tester);
  });

  testWidgets('stays where the user went instead of the requests', (
    tester,
  ) async {
    final window = await pumpApp(tester, AppRoutes.logs);
    await arrive(tester, window, req1);

    router.go(AppRoutes.applications);
    await settle(tester);
    await answer(tester, req1);
    expect(location(), AppRoutes.applications);
    await unmount(tester);
  });

  for (final place in WindowPlace.values) {
    testWidgets('gives the focus back and puts the window back '
        '${place.name} once answered', (tester) async {
      final tray = FakeTray(place: place);
      final window = await pumpApp(tester, AppRoutes.logs, tray: tray);

      await arrive(tester, window, req1);
      expect(tray.calls, ['raise']);

      await answer(tester, req1);
      expect(tray.calls, ['raise', 'lower ${place.name}']);
      await unmount(tester);
    });
  }

  testWidgets('puts the window back where it was before the first request', (
    tester,
  ) async {
    final tray = FakeTray(place: WindowPlace.hidden);
    final window = await pumpApp(tester, AppRoutes.logs, tray: tray);
    await arrive(tester, window, req1);
    tray.place = WindowPlace.behind;
    await arrive(tester, window, req2);

    await answer(tester, req1);
    await answer(tester, req2);
    expect(tray.calls, ['raise', 'raise', 'lower hidden']);
    await unmount(tester);
  });

  testWidgets('keeps the page and the focus of a user already in the window', (
    tester,
  ) async {
    final tray = FakeTray(isWindowFocused: true);
    final window = await pumpApp(
      tester,
      AppRoutes.settingsAddPrivkey,
      tray: tray,
    );
    await tester.showKeyboard(find.byType(TextField).first);

    await arrive(tester, window, req1);
    expect(location(), AppRoutes.settingsAddPrivkey);
    expect(tester.testTextInput.hasAnyClients, isTrue);
    expect(RequestWindow.answersLocked.value, isFalse);

    await answer(tester, req1);
    expect(location(), AppRoutes.settingsAddPrivkey);
    expect(tray.calls, isEmpty);
    await unmount(tester);
  });

  group('with a dialog open', () {
    final dialogField = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );

    Future<void> openDialog(WidgetTester tester) async {
      unawaited(
        showDialog<void>(
          context: tester.element(find.byType(SettingsPage)),
          builder: (_) => const AlertDialog(content: TextField()),
        ),
      );
      await settle(tester);
      await tester.enterText(dialogField, 'half typed');
    }

    Future<void> closeDialog(WidgetTester tester) async {
      Navigator.of(tester.element(dialogField)).pop();
      await settle(tester);
    }

    testWidgets('brings the window forward without changing the page, which '
        'the banner does once the dialog is closed', (tester) async {
      final tray = FakeTray(place: WindowPlace.hidden);
      final window = await pumpApp(tester, AppRoutes.settings, tray: tray);
      await openDialog(tester);

      await arrive(tester, window, req1);
      expect(tray.calls, ['raise']);
      expect(location(), AppRoutes.settings);
      expect(find.text('half typed'), findsOneWidget);

      await closeDialog(tester);
      await tester.tap(find.widgetWithText(FilledButton, l10n.viewRequests));
      await settle(tester);
      expect(location(), AppRoutes.pendingRequest(req1.key));

      await answer(tester, req1);
      expect(location(), AppRoutes.settings);
      expect(tray.calls, ['raise', 'lower hidden']);
      await tester.pump(RequestWindow.lockDuration);
      await unmount(tester);
    });

    testWidgets('opens the next request once the dialog is closed', (
      tester,
    ) async {
      final window = await pumpApp(tester, AppRoutes.settings);
      await openDialog(tester);
      await arrive(tester, window, req1);
      await closeDialog(tester);

      await arrive(tester, window, req2);
      expect(location(), AppRoutes.pendingRequest(req2.key));
      await unmount(tester);
    });
  });

  testWidgets('goes back to the app of a nostrconnect:// link', (tester) async {
    repository.bunker.addPrivateKey(userKeys.privateKey);
    final window = await pumpApp(tester, AppRoutes.applications);
    NostrConnectLinks(repository, router).open(
      'nostrconnect://${'a' * 64}?relay=wss://relay.example.com&secret=abc'
      '&name=linked',
    );
    await settle(tester);
    expect(find.text('linked'), findsOneWidget);

    await arrive(tester, window, req1);
    expect(location(), AppRoutes.pendingRequest(req1.key));

    await answer(tester, req1);
    expect(location(), AppRoutes.addApplication);
    expect(find.text('linked'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('goes back even though an expired request still waits', (
    tester,
  ) async {
    await repository.requestLog.put(
      pending(
        'expired',
        date: DateTime.now().subtract(BunkerRequest.nip46Lifetime),
      ),
    );
    final window = await pumpApp(tester, AppRoutes.logs);
    await arrive(tester, window, req1);

    await answer(tester, req1);
    expect(location(), AppRoutes.logs);
    await unmount(tester);
  });

  testWidgets('does not leave a request that expires while the user reads it', (
    tester,
  ) async {
    final expiring = pending(
      'expiring',
      date: DateTime.now().subtract(
        BunkerRequest.nip46Lifetime - const Duration(milliseconds: 200),
      ),
    );
    final window = await pumpApp(tester, AppRoutes.logs);
    await arrive(tester, window, expiring);
    await tester.runAsync(
      () => Future.delayed(const Duration(milliseconds: 300)),
    );
    expect(expiring.isExpiredAt(DateTime.now()), isTrue);

    await repository.requestLog.put(
      bunkerRequest(
        id: 'other',
        appPubkey: appPubkey,
        bunkerPubkey: bunkerPubkey,
        status: BunkerRequestStatus.processed,
      ),
    );
    await settle(tester);
    expect(location(), AppRoutes.pendingRequest(expiring.key));
    await unmount(tester);
  });

  group('the banner', () {
    final view = find.widgetWithText(FilledButton, l10n.viewRequests);

    Future<void> pumpInWindow(
      WidgetTester tester,
      String location, {
      Size size = const Size(800, 600),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpApp(tester, location, tray: FakeTray(isWindowFocused: true));
    }

    for (final (layout, size) in [
      ('wide', const Size(800, 600)),
      ('narrow', const Size(400, 800)),
    ]) {
      testWidgets('shows on every other page of a $layout window', (
        tester,
      ) async {
        await pumpInWindow(tester, AppRoutes.applications, size: size);
        expect(view, findsNothing);

        await arrive(tester, RequestWindow.to, req1);
        for (final other in [
          AppRoutes.applications,
          AppRoutes.logs,
          AppRoutes.settings,
          AppRoutes.addApplication,
          AppRoutes.settingsAddPrivkey,
        ]) {
          router.go(other);
          await settle(tester);
          expect(view, findsOneWidget, reason: other);
        }
        for (final showing in [
          AppRoutes.requests,
          AppRoutes.pendingRequest(req1.key),
        ]) {
          router.go(showing);
          await settle(tester);
          expect(view, findsNothing, reason: showing);
        }

        router.go(AppRoutes.logs);
        await answer(tester, req1);
        expect(view, findsNothing);
        await unmount(tester);
      });
    }

    testWidgets('names the app, opens its request, and goes back with the text '
        'typed in the page', (tester) async {
      await pumpInWindow(tester, AppRoutes.settingsAddPrivkey);
      await tester.enterText(find.byType(TextField).first, 'half typed');
      await arrive(tester, RequestWindow.to, req1);
      expect(find.text(l10n.appWaitsForAnswer('Alpha')), findsOneWidget);

      await tester.tap(view);
      await tester.pump();
      expect(RequestWindow.answersLocked.value, isTrue);
      await settle(tester);
      expect(location(), AppRoutes.pendingRequest(req1.key));

      await answer(tester, req1);
      expect(location(), AppRoutes.settingsAddPrivkey);
      expect(find.text('half typed'), findsOneWidget);
      await tester.pump(RequestWindow.lockDuration);
      await unmount(tester);
    });

    testWidgets('counts several requests, opens their list, and goes back once '
        'they are all answered', (tester) async {
      await pumpInWindow(tester, AppRoutes.logs);
      await arrive(tester, RequestWindow.to, req1);
      await arrive(tester, RequestWindow.to, req2);
      expect(find.text(l10n.pendingRequestsCount(2)), findsOneWidget);

      await tester.tap(view);
      await settle(tester);
      expect(location(), AppRoutes.requests);

      await answer(tester, req1);
      expect(location(), AppRoutes.requests);
      await answer(tester, req2);
      expect(location(), AppRoutes.logs);
      await tester.pump(RequestWindow.lockDuration);
      await unmount(tester);
    });

    testWidgets('leaves out an expired request', (tester) async {
      await repository.requestLog.put(
        pending(
          'expired',
          date: DateTime.now().subtract(BunkerRequest.nip46Lifetime),
        ),
      );
      await pumpInWindow(tester, AppRoutes.logs);
      expect(view, findsNothing);
      await unmount(tester);
    });

    testWidgets('shows once the user turned the window off', (tester) async {
      await pumpInWindow(tester, AppRoutes.logs);
      await RequestWindow.to.setEnabled(false);
      await arrive(tester, RequestWindow.to, req1);

      await tester.tap(view);
      await settle(tester);
      expect(location(), AppRoutes.pendingRequest(req1.key));
      await answer(tester, req1);
      expect(location(), AppRoutes.logs);
      await tester.pump(RequestWindow.lockDuration);
      await unmount(tester);
    });

    testWidgets('fits a narrow window with large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpInWindow(
        tester,
        AppRoutes.settingsAddPrivkey,
        size: const Size(320, 700),
      );
      await arrive(tester, RequestWindow.to, req1);
      expect(view, findsOneWidget);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  });

  testWidgets('keeps the focus once the user went elsewhere in the window', (
    tester,
  ) async {
    final tray = FakeTray(place: WindowPlace.hidden);
    final window = await pumpApp(tester, AppRoutes.logs, tray: tray);
    await arrive(tester, window, req1);

    router.go(AppRoutes.applications);
    await settle(tester);
    await answer(tester, req1);
    expect(tray.calls, ['raise']);
    await unmount(tester);
  });

  testWidgets('does nothing once turned off', (tester) async {
    final window = await pumpApp(tester, AppRoutes.logs);
    await window.setEnabled(false);

    await arrive(tester, window, req1);
    expect(location(), AppRoutes.logs);
    await unmount(tester);
  });

  testWidgets('locks Allow and Reject for a moment after opening a request', (
    tester,
  ) async {
    final window = await pumpApp(tester, AppRoutes.logs);
    await repository.requestLog.put(req1);
    window.show(req1);
    await tester.pump();
    await tester.pump();

    FilledButton allow() =>
        tester.widget(find.widgetWithText(FilledButton, l10n.allow));
    OutlinedButton reject() =>
        tester.widget(find.widgetWithText(OutlinedButton, l10n.reject));
    expect(RequestWindow.answersLocked.value, isTrue);
    expect(allow().onPressed, isNull);
    expect(reject().onPressed, isNull);

    await tester.pump(RequestWindow.lockDuration);
    expect(allow().onPressed, isNotNull);
    expect(reject().onPressed, isNotNull);
    await unmount(tester);
  });

  test('tells the pages that show the requests to answer', () {
    bool shows(String location) =>
        AppRoutes.showsPendingRequests(Uri.parse(location));

    expect(shows(AppRoutes.requests), isTrue);
    expect(shows(AppRoutes.pendingRequest('key')), isTrue);
    expect(shows(AppRoutes.appRequest('app', 'key')), isTrue);
    expect(shows(AppRoutes.applications), isFalse);
    expect(shows(AppRoutes.logs), isFalse);
    expect(shows(AppRoutes.loggedRequest('key')), isFalse);
    expect(shows(AppRoutes.appActivityRequest('app', 'key')), isFalse);
  });
}

/// A window that is never really shown, whose calls are kept in [calls].
class FakeTray extends TrayService {
  /// Where [raiseWindow] says the window was, null when it was in front.
  WindowPlace? place;
  @override
  final bool isWindowFocused;
  final calls = <String>[];

  FakeTray({this.place = WindowPlace.behind, this.isWindowFocused = false});

  @override
  WindowPlace? raiseWindow() {
    calls.add('raise');
    return place;
  }

  @override
  Future<void> lowerWindow(WindowPlace place) async =>
      calls.add('lower ${place.name}');
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
