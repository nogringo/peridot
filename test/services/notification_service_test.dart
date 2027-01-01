import 'dart:async';
import 'dart:io';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/controllers/request_log.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/services/android_signer.dart';
import 'package:peridot/services/app_lock.dart';
import 'package:peridot/services/notification_service.dart';
import 'package:peridot/services/tray_service.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../bunker/mocks/mock_relay.dart';
import '../helpers/fixtures.dart';

/// What Android says of a tap on a notification.
Map<String, Object> tap(String payload) => {
  'notificationId': 1,
  'notificationResponseType': 0,
  'payload': payload,
};

typedef Shown = ({int id, String title, String body, bool alerts});

final l10n = AppLocalizationsEn();

/// Gets its requests from the test instead of the relays.
class FakeRepository extends Fake implements Repository {
  final requests = StreamController<BunkerRequest>.broadcast();

  @override
  final Bunker bunker = testRepository().bunker;

  @override
  RequestLog requestLog = RequestLog(SqliteAppStorage.inMemory());

  @override
  Stream<BunkerRequest> get newPendingRequests => requests.stream;
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  late bool isGranted;
  late int requests;
  late List<Shown> shown;
  late List<int> cancelled;
  late String? launchPayload;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    isGranted = false;
    requests = 0;
    shown = [];
    cancelled = [];
    launchPayload = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'areNotificationsEnabled':
          return isGranted;
        case 'requestNotificationsPermission':
          requests++;
          return isGranted = true;
        case 'getNotificationAppLaunchDetails':
          return {
            'notificationLaunchedApp': launchPayload != null,
            if (launchPayload != null)
              'notificationResponse': tap(launchPayload!),
          };
        case 'show':
          final arguments = call.arguments as Map;
          shown.add((
            id: arguments['id'],
            title: arguments['title'],
            body: arguments['body'],
            alerts: !(arguments['platformSpecifics']['onlyAlertOnce'] as bool),
          ));
          return null;
        case 'cancel':
          cancelled.add((call.arguments as Map)['id']);
          return null;
        default:
          return true;
      }
    });
  });

  test('is off until Android grants the permission', () async {
    final service = await NotificationService().init();
    expect(service.isNotificationEnabled.value, isFalse);

    await service.requestAndroidPermission();

    expect(requests, 1);
    expect(service.isNotificationEnabled.value, isTrue);
  });

  test('does not ask for a permission that Android granted', () async {
    isGranted = true;
    final service = await NotificationService().init();

    await service.requestAndroidPermission();

    expect(requests, 0);
    expect(service.isNotificationEnabled.value, isTrue);
  });

  test('does not ask once the user turned the notifications off', () async {
    FlutterSecureStorage.setMockInitialValues({
      'notifications_enabled': 'false',
    });
    final service = await NotificationService().init();

    await service.requestAndroidPermission();

    expect(requests, 0);
    expect(service.isNotificationEnabled.value, isFalse);
  });

  group('a request that waits for the user', () {
    late Repository repository;
    late KeyPair user;

    setUp(() async {
      isGranted = true;
      final service = await NotificationService().init();
      user = Bip340.generateKeyPair();
      repository = testRepository();
      await repository.open(SqliteAppStorage.inMemory());
      repository
        ..listenToBunker()
        ..bunker.addPrivateKey(user.privateKey);
      service.notifyRequests(repository);
      addTearDown(repository.bunker.dispose);
    });

    test('is shown without any interface', () async {
      // the test binding answers every HttpClient itself
      HttpOverrides.global = null;
      final relay = MockRelay();
      await relay.startServer();
      addTearDown(relay.stopServer);
      final bunkerKey = Bip340.generateKeyPair();
      final client = const Bip340SignerFactory().createWithNewKeyPair();
      repository.bunker
        ..addPrivateKey(bunkerKey.privateKey)
        ..addApp(
          nip46App(
            appPubkey: client.publicKey,
            bunkerPubkey: bunkerKey.publicKey,
            userPubkey: user.publicKey,
            relays: [relay.url],
            name: 'Example',
            isEnabled: true,
          ),
        )
        ..start();
      final relayManager = RelayManager(
        nostrTransportFactory: webSocketTransportFactory(),
      );
      addTearDown(relayManager.dispose);
      final content = await client.encryptNip44(
        plaintext: '{"id":"1","method":"get_public_key","params":[]}',
        recipientPubkey: bunkerKey.publicKey,
      );
      // the relay does not keep the request for a bunker that listens too late
      while (!relay.activeFilters.any(
        (filter) => filter.pTags?.contains(bunkerKey.publicKey) ?? false,
      )) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final pending = repository.newPendingRequests.first;
      RelayPublishes(relayManager: relayManager).publish(
        await client.sign(
          Nip01Event(
            pubkey: client.publicKey,
            kind: 24133,
            tags: [
              ['p', bunkerKey.publicKey],
            ],
            content: content,
          ),
        ),
        relays: [RelayUrl.parse(relay.url)],
      );
      await pending;
      await pumpEventQueue();

      expect(shown.single.title, 'Example');
      expect(shown.single.body, l10n.pendingRequestsCount(1));
      expect(shown.single.alerts, isTrue);
    });

    test('is not shown when its Android app opened Peridot', () async {
      const connection = Nip55Connection(
        package: 'com.example.app',
        certificate: 'c0ffee',
      );
      repository.bunker.connectAndroidApp(
        connection: connection,
        userPubkey: user.publicKey,
      );

      final pending = repository.newPendingRequests.first;
      repository.bunker.nip55.open(
        Nip55Call(
          connection: connection,
          type: 'sign_event',
          payload: '{"kind":1,"content":"","tags":[],"created_at":1700000000}',
          currentUser: user.publicKey,
        ),
      );
      await pending;
      await pumpEventQueue();

      expect(shown, isEmpty);
    });
  });

  group('the notification of an app', () {
    late FakeRepository repository;
    late DateTime now;

    setUp(() {
      isGranted = true;
      now = DateTime(2026);
      repository = FakeRepository();
      for (final name in ['One', 'Two']) {
        repository.bunker.addApp(
          app(appPubkey: 'app', bunkerPubkey: name, name: name),
        );
      }
      addTearDown(repository.bunker.dispose);
    });

    tearDown(() => AppLock.to = null);

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump();
      }
    }

    Future<void> start(
      WidgetTester tester, {
      AndroidSigner? androidSigner,
      AppLifecycleState state = AppLifecycleState.inactive,
    }) async {
      tester.binding.handleAppLifecycleStateChanged(state);
      final service = await NotificationService(clock: () => now).init();
      service.notifyRequests(repository, androidSigner: androidSigner);
      await settle(tester);
      cancelled.clear();
    }

    Future<BunkerRequest> arrive(
      WidgetTester tester,
      String id, {
      String app = 'One',
    }) async {
      final request = bunkerRequest(id: id, bunkerPubkey: app);
      await repository.requestLog.put(request);
      repository.requests.add(request);
      await settle(tester);
      return request;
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

    testWidgets('alerts once for a burst, then counts it', (tester) async {
      await start(tester);
      for (var i = 0; i < 50; i++) {
        await arrive(tester, '$i');
      }
      expect(shown, hasLength(1));

      await tester.pump(NotificationService.updateDelay);
      await settle(tester);
      expect(shown.map((e) => e.body), [
        l10n.pendingRequestsCount(1),
        l10n.pendingRequestsCount(50),
      ]);
      expect(shown.map((e) => e.alerts), [true, false]);
      expect(shown.map((e) => e.id).toSet(), hasLength(1));
    });

    testWidgets('is its own', (tester) async {
      await start(tester);
      await arrive(tester, '1');
      await arrive(tester, '2', app: 'Two');

      expect(shown.map((e) => e.title), ['One', 'Two']);
      expect(shown.map((e) => e.alerts), [true, true]);
      expect(shown.map((e) => e.id).toSet(), hasLength(2));
    });

    testWidgets('alerts again later, even with a request left', (tester) async {
      await start(tester);
      await arrive(tester, '1');
      now = now.add(NotificationService.quietDuration);
      await arrive(tester, '2');

      expect(shown.map((e) => e.alerts), [true, true]);
    });

    testWidgets('alerts again once the user answered a request', (
      tester,
    ) async {
      await start(tester);
      await arrive(tester, '1');
      final second = await arrive(tester, '2');
      await answer(tester, second);
      await arrive(tester, '3');

      expect(shown.map((e) => e.alerts), [true, true]);
      await tester.pump(NotificationService.updateDelay);
      await settle(tester);
      expect(shown, hasLength(2));
    });

    testWidgets('goes once every request is answered', (tester) async {
      await start(tester);
      final first = await arrive(tester, '1');
      final second = await arrive(tester, '2');

      await answer(tester, first);
      expect(cancelled, isEmpty);
      await answer(tester, second);
      expect(cancelled, [shown.single.id]);

      await tester.pump(NotificationService.updateDelay);
      await settle(tester);
      expect(shown, hasLength(1));
    });

    testWidgets('of the last run goes too', (tester) async {
      final request = bunkerRequest(id: '1', bunkerPubkey: 'One');
      await repository.requestLog.put(request);
      await start(tester);

      await answer(tester, request);
      expect(cancelled, hasLength(1));
    });

    testWidgets('is not shown while Peridot is in front', (tester) async {
      await start(tester, state: AppLifecycleState.resumed);
      await arrive(tester, '1');
      expect(shown, isEmpty);
    });

    testWidgets('is not updated once the user opened Peridot', (tester) async {
      await start(tester);
      await arrive(tester, '1');
      await arrive(tester, '2');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(NotificationService.updateDelay);
      await settle(tester);
      expect(shown, hasLength(1));
    });

    testWidgets('is shown over a locked Peridot', (tester) async {
      AppLock.to = AppLock()..isLocked = true;
      await start(tester, state: AppLifecycleState.resumed);
      await arrive(tester, '1');
      expect(shown, hasLength(1));
    });

    testWidgets('is shown while Peridot only answers an Android app', (
      tester,
    ) async {
      final androidSigner = AndroidSigner(repository)..isOpen = true;
      addTearDown(androidSigner.dispose);
      await start(
        tester,
        androidSigner: androidSigner,
        state: AppLifecycleState.resumed,
      );
      await arrive(tester, '1');
      expect(shown, hasLength(1));
    });
  });

  group('a tap on a notification', () {
    late Repository repository;
    late GoRouter router;
    late NotificationService service;
    final request = bunkerRequest(id: 'req1');
    final other = bunkerRequest(id: 'req2', bunkerPubkey: 'other');

    setUpAll(() => TrayService.to = TrayService());

    setUp(() async {
      service = await NotificationService().init();
      repository = testRepository();
      await repository.open(SqliteAppStorage.inMemory());
      await repository.requestLog.put(request);
      await repository.requestLog.put(other);
      router = GoRouter(
        routes: [GoRoute(path: '/', builder: (_, _) => const SizedBox())],
      );
      addTearDown(repository.bunker.dispose);
    });

    String location() => router.routeInformationProvider.value.uri.path;

    Future<void> tapWhileOpen(String payload) async {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          MethodCall('didReceiveNotificationResponse', tap(payload)),
        ),
        null,
      );
      await pumpEventQueue();
    }

    test('that opens Peridot shows its request', () async {
      launchPayload = request.key;
      await service.openTappedRequests(repository, router);
      expect(location(), AppRoutes.pendingRequest(request.key));
    });

    test('while Peridot is open shows its request', () async {
      await service.openTappedRequests(repository, router);
      expect(location(), '/');

      await tapWhileOpen(request.key);
      expect(location(), AppRoutes.pendingRequest(request.key));
      await tapWhileOpen(other.key);
      expect(location(), AppRoutes.pendingRequest(other.key));
    });

    test('shows its app when several requests wait', () async {
      await repository.requestLog.put(bunkerRequest(id: 'req3'));
      await service.openTappedRequests(repository, router);

      await tapWhileOpen(request.key);
      expect(location(), AppRoutes.manageApp(request.appId));
    });

    test('shows the request left once its own is answered', () async {
      final left = bunkerRequest(id: 'req3');
      await repository.requestLog.put(left);
      await repository.requestLog.put(
        BunkerRequest(
          originalRequest: request.originalRequest,
          status: BunkerRequestStatus.processed,
        ),
      );
      await service.openTappedRequests(repository, router);

      await tapWhileOpen(request.key);
      expect(location(), AppRoutes.pendingRequest(left.key));
    });

    test('shows its request once, as the activity keeps it', () async {
      launchPayload = request.key;
      await service.openTappedRequests(repository, router);
      router.go('/');

      final binding = TestWidgetsFlutterBinding.instance;
      binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpEventQueue();
      expect(location(), '/');

      launchPayload = other.key;
      binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpEventQueue();
      expect(location(), AppRoutes.pendingRequest(other.key));
    });

    test('shows nothing once every request is answered, or unknown', () async {
      await repository.requestLog.put(
        BunkerRequest(
          originalRequest: request.originalRequest,
          status: BunkerRequestStatus.processed,
        ),
      );
      await service.openTappedRequests(repository, router);

      await tapWhileOpen(request.key);
      await tapWhileOpen('unknown');
      expect(location(), '/');
    });

    testWidgets('closes a dialog only to show a request', (tester) async {
      router = GoRouter(
        routes: [
          ShellRoute(
            builder: (_, _, child) => child,
            routes: [
              GoRoute(path: '/', builder: (_, _) => const Text('home')),
              GoRoute(
                path: '${AppRoutes.requests}/:requestKey',
                builder: (_, _) => const Text('request'),
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await service.openTappedRequests(repository, router);
      unawaited(
        showDialog<void>(
          context: tester.element(find.text('home')),
          builder: (_) => const AlertDialog(content: Text('left open')),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tapAndSettle(String payload) async {
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(
            MethodCall('didReceiveNotificationResponse', tap(payload)),
          ),
          null,
        );
        await tester.pumpAndSettle();
      }

      await tapAndSettle('unknown');
      expect(find.text('left open'), findsOneWidget);

      await tapAndSettle(request.key);
      expect(find.text('left open'), findsNothing);
      expect(find.text('request').hitTestable(), findsOneWidget);
    });
  });
}
