import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:dostr_noble/dostr_noble.dart';
import 'package:dostr_rust_verifier/dostr_rust_verifier.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/config.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/settings/controllers/settings_controller.dart';
import 'package:peridot/services/notification_service.dart';
import 'package:peridot/services/remote_signers.dart';
import 'package:peridot/services/tray_service.dart';
import 'package:peridot/theme.dart';
import 'package:toastification/toastification.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Otherwise the browser menu covers the app's own right-click menus.
  if (kIsWeb) await BrowserContextMenu.disableContextMenu();

  final relayManager = RelayManager(
    nostrTransportFactory: webSocketTransportFactory(),
  );
  final relayReqs = RelayReqs(
    relayManager: relayManager,
    eventVerifier: kIsWeb ? const WebEventVerifier() : RustEventVerifier(),
  );
  final nip65Fetcher = Nip65Fetcher(reqs: relayReqs);
  Repository.metadataFetcher = MetadataFetcher(
    reqs: relayReqs,
    nip65Fetcher: nip65Fetcher,
  );
  Repository.contactListFetcher = OutboxFetcher(
    reqs: relayReqs,
    kind: 3,
    nip65Fetcher: nip65Fetcher,
  );

  final relayPublishes = RelayPublishes(relayManager: relayManager);
  final LocalSignerFactory signerFactory = kIsWeb
      ? const WebSignerFactory()
      : const Bip340SignerFactory();
  Repository.bunker = Bunker(
    relayReqs: relayReqs,
    relayPublishes: relayPublishes,
    signerFactory: signerFactory,
    defaultBunkerRelays: const [
      'wss://relay.nmail.li',
      'wss://relay.primal.net',
    ],
  );
  Repository.remoteSigners = RemoteSigners(
    relayReqs: relayReqs,
    relayPublishes: relayPublishes,
    signerFactory: signerFactory,
  );

  final repository = Repository();
  await repository.loadApp();
  Repository.to = repository;

  TrayService.to = await TrayService().init();
  NotificationService.to = await NotificationService().init();

  SettingsController.to = SettingsController();
  SettingsController.to.checkAutoStartStatus();

  runApp(const MainApp());
}

class MainApp extends StatelessWidget {
  const MainApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ToastificationWrapper(
      child: MaterialApp.router(
        routerConfig: AppRoutes.router,
        title: appTitle,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        builder: (context, child) => AnnotatedRegion(
          value: navigationBarStyle(Theme.of(context).brightness),
          // toastification still renders with package:flutter/material.dart widgets.
          // ignore: deprecated_member_use
          child: MaterialUiCompatibilityBridge(child: child!),
        ),
        supportedLocales: AppLocalizations.supportedLocales,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        themeMode: ThemeMode.system,
      ),
    );
  }
}
