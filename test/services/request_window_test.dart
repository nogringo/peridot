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

BunkerRequest pending(String id) =>
    bunkerRequest(id: id, appPubkey: appPubkey, bunkerPubkey: bunkerPubkey);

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
      app(appPubkey: appPubkey, bunkerPubkey: bunkerPubkey, userPubkey: user),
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
    return RequestWindow(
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

  testWidgets('goes back to the app of a nostrconnect:// link', (tester) async {
    repository.bunker.addPrivateKey(userKeys.privateKey);
    final window = await pumpApp(tester, AppRoutes.applications);
    NostrConnectLinks(router).open(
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

  testWidgets('keeps the focus of a user already in the window', (
    tester,
  ) async {
    final tray = FakeTray(place: null);
    final window = await pumpApp(tester, AppRoutes.requests, tray: tray);

    await arrive(tester, window, req1);
    await answer(tester, req1);
    expect(tray.calls, ['raise']);
    await unmount(tester);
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
  final calls = <String>[];

  FakeTray({this.place = WindowPlace.behind});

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
