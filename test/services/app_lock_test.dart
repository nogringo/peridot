import 'dart:async';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/screens/backup_account/backup_account_controller.dart';
import 'package:peridot/screens/settings/security_settings_view.dart';
import 'package:peridot/services/android_signer.dart';
import 'package:peridot/services/app_lock.dart';
import 'package:peridot/services/device_auth.dart';
import 'package:peridot/services/request_window.dart';
import 'package:peridot/storage/secure_storage.dart';
import 'package:peridot/widgets/lock_gate.dart';

import '../helpers/fixtures.dart';

final l10n = AppLocalizationsEn();

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  late DateTime now;

  /// The dialogs of the system, which the test answers.
  late List<Completer<String>> dialogs;
  late List<String> platformCalls;

  setUp(() {
    now = DateTime(2026);
    dialogs = [];
    platformCalls = [];
    messenger.setMockMethodCallHandler(const MethodChannel('peridot/auth'), (
      call,
    ) {
      dialogs.add(Completer());
      return dialogs.last.future;
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('peridot/nip55'),
      (_) async => null,
    );
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      platformCalls.add(call.method);
      return null;
    });
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  tearDown(() => AppLock.to = null);

  void move(List<AppLifecycleState> states) =>
      states.forEach(binding.handleAppLifecycleStateChanged);
  void leave() => move([
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]);
  void comeBack() => move([
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]);

  Future<AppLock> createLock({
    bool isEnabled = true,
    LockDelay delay = LockDelay.oneMinute,
    AndroidSigner? androidSigner,
  }) async {
    FlutterSecureStorage.setMockInitialValues({
      if (isEnabled) 'app_lock': 'true',
      'app_lock_delay': delay.name,
    });
    final lock = await AppLock(
      androidSigner: androidSigner,
      now: () => now,
    ).init();
    addTearDown(lock.dispose);
    return lock;
  }

  Future<void> answer(WidgetTester tester, String result) async {
    dialogs.last.complete(result);
    await tester.pump();
    // the answers unlock, and Peridot had the time to come back
    await tester.pump(RequestWindow.lockDuration);
  }

  Future<AppLock> createUnlocked(
    WidgetTester tester, {
    LockDelay delay = LockDelay.oneMinute,
  }) async {
    final lock = await createLock(delay: delay);
    lock.askOnReturn();
    await answer(tester, 'confirmed');
    expect(lock.isLocked, isFalse);
    return lock;
  }

  testWidgets('is off until the user turns it on', (tester) async {
    final lock = await createLock(isEnabled: false);
    lock.askOnReturn();
    leave();
    now = now.add(const Duration(days: 1));
    comeBack();

    expect(lock.isLocked, isFalse);
    expect(await lock.confirmUser(), isTrue);
    expect(dialogs, isEmpty);
  });

  testWidgets('starts locked, and asks once', (tester) async {
    final lock = await createLock();
    expect(lock.isLocked, isTrue);

    lock.askOnReturn();
    expect(dialogs, hasLength(1));
    // the dialog takes the focus, then gives it back
    move([AppLifecycleState.inactive]);
    dialogs.last.complete('refused');
    await tester.pump();
    move([AppLifecycleState.resumed]);
    await tester.pump(const Duration(seconds: 1));

    expect(lock.isLocked, isTrue);
    expect(dialogs, hasLength(1));

    leave();
    comeBack();
    expect(dialogs, hasLength(2));
    await answer(tester, 'confirmed');
    expect(lock.isLocked, isFalse);
  });

  testWidgets('locks once it is not used for a while', (tester) async {
    final lock = await createUnlocked(tester);

    await tester.pump(const Duration(seconds: 50));
    await tester.tapAt(Offset.zero);
    await tester.pump(const Duration(seconds: 50));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.pump(const Duration(seconds: 50));
    expect(lock.isLocked, isFalse);

    await tester.pump(const Duration(seconds: 10));
    expect(lock.isLocked, isTrue);
    expect(dialogs, hasLength(1), reason: 'nobody is there to answer');
  });

  for (final (name, change) in [
    ('slept', const Duration(minutes: 2)),
    ('went back in time', const Duration(minutes: -2)),
  ]) {
    testWidgets('locks when the device $name', (tester) async {
      final lock = await createUnlocked(tester);
      leave();
      now = now.add(change);
      comeBack();
      expect(lock.isLocked, isTrue);
      expect(dialogs, hasLength(2));
      await answer(tester, 'confirmed');
    });

    testWidgets('a touch does not keep it open when the device $name', (
      tester,
    ) async {
      final lock = await createUnlocked(tester);
      now = now.add(change);
      await tester.tapAt(Offset.zero);
      expect(lock.isLocked, isTrue);
    });
  }

  testWidgets('stays open for a short absence', (tester) async {
    final lock = await createUnlocked(tester);
    leave();
    now = now.add(const Duration(seconds: 30));
    comeBack();
    expect(lock.isLocked, isFalse);
    expect(dialogs, hasLength(1));
  });

  group('as soon as the user leaves', () {
    testWidgets('locks, but not under the notification shade', (tester) async {
      final lock = await createUnlocked(tester, delay: LockDelay.leaving);
      move([AppLifecycleState.inactive, AppLifecycleState.resumed]);
      expect(lock.isLocked, isFalse);

      leave();
      expect(lock.isLocked, isTrue);
    });

    testWidgets('locks when they leave from a dialog of the system', (
      tester,
    ) async {
      final lock = await createUnlocked(tester, delay: LockDelay.leaving);
      final confirmed = lock.confirmUser();
      leave();
      dialogs.last.complete('refused');
      await tester.pump();
      expect(await confirmed, isFalse);
      expect(lock.isLocked, isFalse);

      await tester.pump(const Duration(seconds: 1));
      expect(lock.isLocked, isTrue);
    });

    testWidgets('locks behind another window', (tester) async {
      final lock = await createUnlocked(tester, delay: LockDelay.leaving);
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      move([AppLifecycleState.inactive]);
      debugDefaultTargetPlatformOverride = null;
      expect(lock.isLocked, isTrue);
    });
  });

  testWidgets('only the user changes the settings', (tester) async {
    final lock = await createLock(isEnabled: false);

    var change = lock.setEnabled(true);
    await answer(tester, 'notSetUp');
    expect(await change, DeviceAuthResult.notSetUp);
    expect(lock.isEnabled, isFalse);

    change = lock.setEnabled(true);
    await answer(tester, 'confirmed');
    await change;
    expect(lock.isEnabled, isTrue);
    expect(lock.isLocked, isFalse);
    expect(await secureStorage.read(key: 'app_lock'), 'true');

    change = lock.setDelay(LockDelay.oneHour);
    await answer(tester, 'refused');
    await change;
    expect(lock.delay, LockDelay.oneMinute);

    change = lock.setEnabled(false);
    await answer(tester, 'refused');
    await change;
    expect(lock.isEnabled, isTrue);
    expect(await secureStorage.read(key: 'app_lock'), 'true');
  });

  testWidgets('asks again before it copies a key', (tester) async {
    AppLock.to = await createUnlocked(tester);
    final user = Bip340.generateKeyPair();
    final repository = testRepository()..bunker.addPrivateKey(user.privateKey);
    addTearDown(repository.bunker.dispose);
    final controller = BackupAccountController(repository, user.publicKey);
    addTearDown(controller.dispose);
    late BuildContext context;
    await tester.pumpWidget(
      Localizations(
        locale: const Locale('en'),
        delegates: AppLocalizations.localizationsDelegates,
        child: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pump();

    for (final copy in [
      controller.copyUnsecureBackup,
      (BuildContext context) {
        controller.passwordFieldController.text = 'password';
        return controller.copySecureBackup(context);
      },
    ]) {
      dialogs.clear();
      final copied = copy(context);
      expect(dialogs, hasLength(1));
      await answer(tester, 'refused');
      await copied;
      expect(controller.hasCopiedBackup, isFalse);
    }

    final copied = controller.copyUnsecureBackup(context);
    await answer(tester, 'confirmed');
    await copied;
    expect(controller.hasCopiedBackup, isTrue);
  });

  testWidgets('does not ask for a call that the rules answer', (tester) async {
    final repository = testRepository();
    final user = Bip340.generateKeyPair();
    repository
      ..usersPubkeys = {user.publicKey}
      ..bunker.addPrivateKey(user.privateKey);
    addTearDown(repository.bunker.dispose);
    final signer = AndroidSigner(repository);
    addTearDown(signer.dispose);
    final lock = await createLock(androidSigner: signer);

    signer
      ..isOpen = true
      ..update();
    expect(lock.isWaitingForCall, isTrue);
    expect(dialogs, isEmpty);

    // a login, which waits for the user
    final login = signer.open(
      AndroidCall(
        const Nip55Call(
          connection: Nip55Connection(
            package: 'com.example.app',
            certificate: 'c0ffee',
          ),
          type: 'get_public_key',
          payload: '',
        ),
      ),
    );
    expect(dialogs, hasLength(1));
    await answer(tester, 'confirmed');
    expect(lock.isLocked, isFalse);
    signer.close();
    await login;
  });

  group('LockGate', () {
    late GoRouter router;

    Future<AppLock> pumpApp(WidgetTester tester, AppLock lock) async {
      router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('home')),
            routes: [
              GoRoute(
                path: 'page',
                builder: (_, _) => const Scaffold(body: TextField()),
              ),
            ],
          ),
        ],
        initialLocation: '/page',
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (_, child) => LockGate(
            lock: lock,
            backButtonDispatcher: router.backButtonDispatcher,
            child: child!,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return lock;
    }

    testWidgets('hides the pages, which keep their state', (tester) async {
      final lock = await createUnlocked(tester);
      await pumpApp(tester, lock);
      await tester.enterText(find.byType(TextField), 'draft');

      lock.lock();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text(l10n.appLocked), findsOneWidget);
      expect(tester.testTextInput.hasAnyClients, isFalse);

      await tester.tap(find.text(l10n.unlock));
      await answer(tester, 'notSetUp');
      expect(find.text(l10n.deviceAuthNotSetUp), findsOneWidget);

      await tester.tap(find.text(l10n.unlock));
      dialogs.last.complete('confirmed');
      await tester.pump();
      expect(RequestWindow.answersLocked.value, isTrue);
      expect(find.text('draft'), findsOneWidget);
      expect(find.text(l10n.appLocked), findsNothing);
      await tester.pump(RequestWindow.lockDuration);
    });

    testWidgets('back leaves Peridot and not the page it hides', (
      tester,
    ) async {
      final lock = await createUnlocked(tester);
      await pumpApp(tester, lock);
      lock.lock();
      await tester.pumpAndSettle();

      platformCalls.clear();
      await binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(platformCalls, contains('SystemNavigator.pop'));
      expect(router.state.uri.path, '/page');

      unawaited(lock.unlock());
      await answer(tester, 'confirmed');
      await binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/');
    });
  });

  testWidgets('the settings offer when to lock once it is on', (tester) async {
    final lock = await createLock(isEnabled: false);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(child: SecuritySettingsView(lock: lock)),
        ),
      ),
    );
    expect(find.text(l10n.lockDelay), findsNothing);

    await tester.tap(find.byType(Switch));
    await answer(tester, 'confirmed');
    await tester.pumpAndSettle();
    expect(find.text('1 minute without use'), findsOneWidget);

    await tester.tap(find.text('5 minutes without use'));
    await answer(tester, 'confirmed');
    expect(lock.delay, LockDelay.fiveMinutes);
  });
}
