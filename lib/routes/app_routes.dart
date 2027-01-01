import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/screens/add_privkey/add_privkey_page.dart';
import 'package:peridot/screens/add_remote_signer/add_remote_signer_page.dart';
import 'package:peridot/screens/add_application/add_application_page.dart';
import 'package:peridot/screens/android_app/android_app_page.dart';
import 'package:peridot/screens/backup/backup_page.dart';
import 'package:peridot/screens/backup/restore_backup_page.dart';
import 'package:peridot/screens/home/home_shell.dart';
import 'package:peridot/screens/home/home_tab_page.dart';
import 'package:peridot/screens/request/request_page.dart';
import 'package:peridot/screens/settings/settings_page.dart';
import 'package:peridot/screens/backup_account/backup_account_page.dart';
import 'package:peridot/screens/manage_app/app_activity_page.dart';
import 'package:peridot/screens/manage_app/manage_app_page.dart';
import 'package:peridot/services/android_signer.dart';

class AppRoutes {
  static final navigatorKey = GlobalKey<NavigatorState>();
  static BuildContext get context => navigatorKey.currentContext!;

  static const String applications = '/';
  static const String requests = '/requests';
  static const String logs = '/logs';
  static const tabs = [applications, requests, logs];
  static const String addPrivkey = '/add-nsec';

  /// Shows an Android app that opened Peridot what it needs, and nothing else.
  static const String androidApp = '/android-app';

  /// Its extra can be the nostrconnect:// link of the app, which is not in the
  /// location: it would offer to connect the app again each time it is opened.
  static const String addApplication = '/add-application';
  static const String settings = '/settings';
  static const String settingsAddPrivkey = '/settings/add-nsec';
  static const String backup = '/settings/backup';
  static const String restoreBackup = '/settings/restore-backup';

  /// [restoreBackup] while there is no account.
  static const String firstRestoreBackup = '/add-nsec/restore-backup';
  static String backupAccount(String pubkey) =>
      '/settings/backup-account/$pubkey';

  /// [appId] is an [App.id].
  static String manageApp(String appId) => '/manage-app/$appId';
  static String appRequest(String appId, String requestKey) =>
      '${manageApp(appId)}/request/$requestKey';
  static String appActivity(String appId) => '${manageApp(appId)}/activity';
  static String appActivityRequest(String appId, String requestKey) =>
      '${appActivity(appId)}/$requestKey';
  static String pendingRequest(String requestKey) => '$requests/$requestKey';
  static String loggedRequest(String requestKey) => '$logs/$requestKey';

  /// Whether [location] is the requests tab or the page of a request to
  /// answer.
  static bool showsPendingRequests(Uri location) =>
      location.path == requests ||
      location.path.startsWith('$requests/') ||
      location.path.contains('/request/');

  /// Shows a page that the user asked for from outside of Peridot. Closes the
  /// dialogs and the scanner left open, which would cover it.
  static void showOnTop(GoRouter router, String location, {Object? extra}) {
    router.routerDelegate.navigatorKey.currentState?.popUntil(
      (route) => route.settings is Page,
    );
    router.go(location, extra: extra);
  }

  /// The router of the app, which sends to [addPrivkey] while [repository]
  /// has no account, and to [androidApp] while [androidSigner] is open.
  static GoRouter createRouter(
    Repository repository, {
    AndroidSigner? androidSigner,
  }) {
    // Repository notifies on every bunker request, the redirect only cares about this.
    final hasAccounts = ValueNotifier(repository.usersPubkeys.isNotEmpty);
    repository.addListener(
      () => hasAccounts.value = repository.usersPubkeys.isNotEmpty,
    );

    final isForAndroidApp = ValueNotifier(androidSigner?.isOpen ?? false);
    androidSigner?.addListener(
      () => isForAndroidApp.value = androidSigner.isOpen,
    );
    var returnLocation = applications;
    Object? returnExtra;

    final router = GoRouter(
      navigatorKey: navigatorKey,
      refreshListenable: Listenable.merge([hasAccounts, isForAndroidApp]),
      redirect: (context, state) {
        final location = state.matchedLocation;
        // also once the account is added, to back it up
        if (location.startsWith(addPrivkey)) return null;
        if (!hasAccounts.value) return addPrivkey;
        if (isForAndroidApp.value == (location == androidApp)) return null;
        if (!isForAndroidApp.value) return returnLocation;
        returnLocation = state.uri.toString();
        returnExtra = state.extra;
        return androidApp;
      },
      onException: (context, state, router) => router.go(applications),
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, navigationShell) =>
              HomeShell(state: state, navigationShell: navigationShell),
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: applications,
                  builder: (context, state) =>
                      const HomeTabPage(tab: HomeTab.applications),
                  routes: [
                    GoRoute(
                      path: 'add-application',
                      builder: (context, state) {
                        final link = state.extra as String?;
                        // go_router keeps the page when only the link changes
                        return AddApplicationPage(
                          key: ValueKey(link),
                          link: link,
                        );
                      },
                    ),
                    GoRoute(
                      path: 'manage-app/:appId',
                      builder: (context, state) =>
                          ManageAppPage(appId: state.pathParameters['appId']!),
                      routes: [
                        _requestRoute('request/:requestKey'),
                        GoRoute(
                          path: 'activity',
                          builder: (context, state) => AppActivityPage(
                            appId: state.pathParameters['appId']!,
                          ),
                          routes: [_requestRoute(':requestKey')],
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: requests,
                  builder: (context, state) =>
                      const HomeTabPage(tab: HomeTab.requests),
                  routes: [_requestRoute(':requestKey')],
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: logs,
                  builder: (context, state) =>
                      const HomeTabPage(tab: HomeTab.logs),
                  routes: [_requestRoute(':requestKey')],
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: settings,
                  builder: (context, state) => const SettingsPage(),
                  routes: [
                    GoRoute(
                      path: 'add-nsec',
                      builder: (context, state) => const AddPrivkeyPage(),
                      routes: [_remoteSignerRoute(), _newAccountBackupRoute()],
                    ),
                    GoRoute(
                      path: 'backup',
                      builder: (context, state) => const BackupPage(),
                    ),
                    _restoreBackupRoute(),
                    GoRoute(
                      path: 'backup-account/:pubkey',
                      builder: (context, state) => BackupAccountPage(
                        pubkey: state.pathParameters['pubkey']!,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        if (androidSigner != null)
          GoRoute(
            path: androidApp,
            // without a transition, which would show the page the app covers
            pageBuilder: (context, state) =>
                NoTransitionPage(child: AndroidAppPage(signer: androidSigner)),
          ),
        GoRoute(
          path: addPrivkey,
          builder: (context, state) => const AddPrivkeyPage(),
          routes: [
            _remoteSignerRoute(),
            _newAccountBackupRoute(),
            _restoreBackupRoute(),
          ],
        ),
      ],
    );
    // A redirect drops the extra, such as the link of [addApplication].
    isForAndroidApp.addListener(() {
      if (isForAndroidApp.value) return;
      router.go(returnLocation, extra: returnExtra);
    });
    return router;
  }

  static GoRoute _remoteSignerRoute() => GoRoute(
    path: 'remote-signer',
    builder: (context, state) => const AddRemoteSignerPage(),
  );

  static GoRoute _restoreBackupRoute() => GoRoute(
    path: 'restore-backup',
    builder: (context, state) => const RestoreBackupPage(),
  );

  static GoRoute _newAccountBackupRoute() => GoRoute(
    path: 'backup/:pubkey',
    builder: (context, state) => BackupAccountPage(
      pubkey: state.pathParameters['pubkey']!,
      isNewAccount: true,
    ),
  );

  static GoRoute _requestRoute(String path) => GoRoute(
    path: path,
    builder: (context, state) {
      final requestKey = state.pathParameters['requestKey']!;
      // go_router keeps the page when only the request changes
      return RequestPage(key: ValueKey(requestKey), requestKey: requestKey);
    },
  );
}
