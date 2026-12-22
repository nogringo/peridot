import 'dart:async';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:dostr_noble/dostr_noble.dart';
import 'package:dostr_rust_verifier/dostr_rust_verifier.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/config.dart';
import 'package:peridot/controllers/event_lookup.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/settings/controllers/settings_controller.dart';
import 'package:peridot/screens/startup_error_app.dart';
import 'package:peridot/services/android_signer.dart';
import 'package:peridot/services/app_lock.dart';
import 'package:peridot/services/background_service.dart';
import 'package:peridot/services/device_auth.dart';
import 'package:peridot/services/nostr_connect_links.dart';
import 'package:peridot/services/notification_service.dart';
import 'package:peridot/services/remote_signers.dart';
import 'package:peridot/services/request_window.dart';
import 'package:peridot/services/tray_service.dart';
import 'package:peridot/services/update_checker.dart';
import 'package:peridot/theme.dart';
import 'package:peridot/widgets/lock_gate.dart';
import 'package:toastification/toastification.dart';

void main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  // Otherwise the browser menu covers the app's own right-click menus.
  if (kIsWeb) await BrowserContextMenu.disableContextMenu();

  final relayManager = RelayManager(
    nostrTransportFactory: webSocketTransportFactory(
      // each ping wakes the radio of a phone, where Peridot runs all day
      pingInterval: AndroidSigner.isSupported
          ? const Duration(minutes: 1)
          : const Duration(seconds: 10),
    ),
  );
  final relayReqs = RelayReqs(
    relayManager: relayManager,
    eventVerifier: kIsWeb ? const WebEventVerifier() : RustEventVerifier(),
  );
  final nip65Fetcher = Nip65Fetcher(reqs: relayReqs);
  final relayPublishes = RelayPublishes(relayManager: relayManager);
  final LocalSignerFactory signerFactory = kIsWeb
      ? const WebSignerFactory()
      : const Bip340SignerFactory();
  final repository = Repository(
    bunker: Bunker(
      relayReqs: relayReqs,
      relayPublishes: relayPublishes,
      signerFactory: signerFactory,
      defaultBunkerRelays: const [
        'wss://relay.nmail.li',
        'wss://relay.primal.net',
      ],
    ),
    metadataFetcher: MetadataFetcher(
      reqs: relayReqs,
      nip65Fetcher: nip65Fetcher,
    ),
    lookUpCurrentEvent: freshEventLookup(relayReqs, nip65Fetcher: nip65Fetcher),
    remoteSigners: RemoteSigners(
      relayReqs: relayReqs,
      relayPublishes: relayPublishes,
      signerFactory: signerFactory,
    ),
  );
  try {
    await repository.loadApp();
  } catch (error) {
    return runApp(StartupErrorApp(error: error));
  }

  AndroidSigner? androidSigner;
  Future<void>? shown;
  if (AndroidSigner.isSupported) {
    androidSigner = AndroidSigner(repository);
    final network = androidSigner.networks.first;
    await androidSigner.listen();
    shown = _untilShown();
    // Without either, Android started Peridot to answer the other apps, which
    // needs neither the relays nor the interface.
    await Future.any([shown, network]);
  }

  TrayService.to = await TrayService().init();
  NotificationService.to = await NotificationService().init()
    ..notifyRequests(repository, androidSigner: androidSigner);

  repository.bunker.start();
  repository.followRemoteSigners();
  if (androidSigner != null) {
    androidSigner.networks.listen((_) async {
      await relayManager.reconnectClosedConnections();
      repository.bunker.start();
    });
    BackgroundService.to = await BackgroundService(repository).init();
  }

  SettingsController.to = SettingsController(repository);
  SettingsController.to.checkAutoStartStatus();

  final router = AppRoutes.createRouter(
    repository,
    androidSigner: androidSigner,
  );
  if (TrayService.isSupported) {
    RequestWindow.to = await RequestWindow(
      repository: repository,
      router: router,
      tray: TrayService.to,
    ).init();
  }

  if (DeviceAuth.isSupported) {
    AppLock.to = await AppLock(androidSigner: androidSigner).init();
  }

  await shown;
  await NotificationService.to.openTappedRequests(repository, router);
  final links = NostrConnectLinks(router);
  await links.listen(arguments);
  androidSigner?.links.listen(links.open);
  UpdateChecker.to = await UpdateChecker().init();
  runApp(MainApp(repository: repository, router: router));
  AppLock.to?.askOnReturn();
}

/// Waits for an activity.
Future<void> _untilShown() async {
  bool isShown(AppLifecycleState? state) =>
      state != null && state != AppLifecycleState.detached;
  if (isShown(WidgetsBinding.instance.lifecycleState)) return;

  final shown = Completer<void>();
  final listener = AppLifecycleListener(
    onStateChange: (state) {
      if (isShown(state) && !shown.isCompleted) shown.complete();
    },
  );
  await shown.future;
  listener.dispose();
}

class MainApp extends StatelessWidget {
  final Repository repository;
  final GoRouter router;

  const MainApp({super.key, required this.repository, required this.router});

  @override
  Widget build(BuildContext context) {
    return RepositoryScope(
      repository: repository,
      child: ToastificationWrapper(
        child: MaterialApp.router(
          routerConfig: router,
          title: appTitle,
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          builder: (context, child) => AnnotatedRegion(
            value: navigationBarStyle(Theme.of(context).brightness),
            // toastification still renders with package:flutter/material.dart widgets.
            // ignore: deprecated_member_use
            child: MaterialUiCompatibilityBridge(
              child: switch (AppLock.to) {
                final lock? => LockGate(
                  lock: lock,
                  backButtonDispatcher: router.backButtonDispatcher,
                  child: child!,
                ),
                null => child!,
              },
            ),
          ),
          supportedLocales: AppLocalizations.supportedLocales,
          theme: appTheme(Brightness.light),
          darkTheme: appTheme(Brightness.dark),
          themeMode: ThemeMode.system,
        ),
      ),
    );
  }
}
