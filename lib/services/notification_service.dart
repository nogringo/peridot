import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/services/tray_service.dart';
import 'package:peridot/storage/secure_storage.dart';
import 'package:peridot/utils/system_localizations.dart';
import 'package:peridot/utils/translate_permission.dart';

// Top-level function for background notification handling
@pragma('vm:entry-point')
void notificationTapBackground(NotificationResponse response) {
  // Handle background notification tap
  // Since this is a background handler, we can't directly access the NotificationService instance
  // The actual handling will be done when the app comes to foreground
}

class NotificationAction {
  final String id;
  final String title;

  NotificationAction({required this.id, required this.title});
}

class NotificationService {
  static late final NotificationService to;

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  // Notification channel constants (system-level, not user-facing in app)
  static const String _permissionChannelId = 'permission_channel';
  static const String _permissionChannelName = 'Permission Notifications';
  static const String _permissionChannelDescription =
      'Notifications for permission requests';
  static const String _defaultActionName = 'Open notification';

  // Store callbacks for permission requests
  final Map<int, Function(bool)> _permissionCallbacks = {};

  Future<void> Function(String requestKey)? _openRequest;

  /// The request of the last notification tapped.
  String? _tappedRequest;

  // Observable for notification enabled state
  final isNotificationEnabled = ValueNotifier(true);

  static bool get isSupported =>
      !kIsWeb || WebFlutterLocalNotificationsPlugin.isSupported;

  // The plugin reads window.Notification unguarded, which some browsers lack.
  WebFlutterLocalNotificationsPlugin? get _webPlugin => isSupported
      ? _notifications
            .resolvePlatformSpecificImplementation<
              WebFlutterLocalNotificationsPlugin
            >()
      : null;

  AndroidFlutterLocalNotificationsPlugin? get _androidPlugin => _notifications
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  // Browsers require an explicit grant, requested from a user gesture.
  bool get _hasPermission =>
      !kIsWeb ||
      _webPlugin?.permissionStatus == WebNotificationPermission.granted;

  Future<NotificationService> init() async {
    // Load saved notification preference
    final savedPref = await secureStorage.read(key: 'notifications_enabled');
    final hasPermission =
        await _androidPlugin?.areNotificationsEnabled() ?? _hasPermission;
    isNotificationEnabled.value = savedPref != 'false' && hasPermission;

    const androidSettings = AndroidInitializationSettings('ic_notification');

    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const linuxSettings = LinuxInitializationSettings(
      defaultActionName: _defaultActionName,
    );

    const windowsSettings = WindowsInitializationSettings(
      appName: 'Peridot',
      appUserModelId: 'io.github.nogringo.peridot',
      guid: '7b1565e4-22ff-42ab-96b6-de142e608e98',
    );

    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
      macOS: darwinSettings,
      linux: linuxSettings,
      windows: windowsSettings,
    );

    await _notifications.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: _onNotificationTapped,
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );

    return this;
  }

  /// Shows a notification for each request of [repository] that starts to wait
  /// for the user.
  void notifyRequests(Repository repository) {
    repository.newPendingRequests.listen((request) {
      // an Android app already opened Peridot for its request
      if (request.originalRequest.origin is Nip55Origin) return;

      final l10n = systemLocalizations();
      final app = repository.bunker.appWithId(request.appId);
      showNotification(
        title: l10n.newPendingRequest,
        body: l10n.newPendingRequestBody(app?.name ?? l10n.deletedApp),
        payload: request.key,
      );
    });
  }

  /// Shows with [router] the request of each notification that the user taps,
  /// starting with the one that opened Peridot, if it still waits for them.
  Future<void> openTappedRequests(
    Repository repository,
    GoRouter router,
  ) async {
    _openRequest = (requestKey) async {
      final request = await repository.requestLog.get(requestKey);
      if (request?.status != BunkerRequestStatus.pending) return;
      router.go(AppRoutes.pendingRequest(requestKey));
    };
    AppLifecycleListener(onResume: _openLaunchRequest);
    await _openLaunchRequest();
  }

  /// A tap that creates the Android activity is only in its intent, which the
  /// activity then keeps.
  Future<void> _openLaunchRequest() async {
    final launch = await _androidPlugin?.getNotificationAppLaunchDetails();
    await _openRequestOf(launch?.notificationResponse);
  }

  Future<void> _openRequestOf(NotificationResponse? response) async {
    final requestKey = response?.payload;
    final openRequest = _openRequest;
    if (requestKey == null || openRequest == null) return;
    if (requestKey == _tappedRequest) return;
    _tappedRequest = requestKey;
    await openRequest(requestKey);
  }

  Future<void> setNotificationsEnabled(bool enabled) async {
    if (enabled && !await requestPermissions()) return;
    isNotificationEnabled.value = enabled;
    await secureStorage.write(key: 'notifications_enabled', value: '$enabled');
  }

  /// Asks for what Android 13 needs to show the requests of NIP-46 apps,
  /// unless the user turned the notifications off.
  Future<void> requestAndroidPermission() async {
    if (_androidPlugin == null || isNotificationEnabled.value) return;
    final savedPref = await secureStorage.read(key: 'notifications_enabled');
    if (savedPref == 'false') return;
    isNotificationEnabled.value = await requestPermissions();
  }

  void _onNotificationTapped(NotificationResponse response) {
    if (response.notificationResponseType ==
        NotificationResponseType.selectedNotification) {
      TrayService.to.showWindow();
      _openRequestOf(response);
    }

    // Handle notification action
    if (response.actionId != null) {
      final notificationId = response.id;
      if (notificationId != null) {
        final callback = _permissionCallbacks[notificationId];
        if (callback != null) {
          // Call the callback based on action
          if (response.actionId == 'authorize') {
            callback(true);
          } else if (response.actionId == 'reject') {
            callback(false);
          }
          // Remove callback after use
          _permissionCallbacks.remove(notificationId);
        }
      }
    }
  }

  Future<bool> requestPermissions() async {
    if (kIsWeb) {
      return await _webPlugin?.requestNotificationsPermission() ?? false;
    }

    if (_androidPlugin case final androidPlugin?) {
      final granted = await androidPlugin.requestNotificationsPermission();
      return granted ?? false;
    }

    final iosPlugin = _notifications
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();

    if (iosPlugin != null) {
      final granted = await iosPlugin.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      return granted ?? false;
    }

    final macosPlugin = _notifications
        .resolvePlatformSpecificImplementation<
          MacOSFlutterLocalNotificationsPlugin
        >();

    if (macosPlugin != null) {
      final granted = await macosPlugin.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      return granted ?? false;
    }

    return true;
  }

  Future<int?> showPermissionRequestNotification({
    required BuildContext context,
    required String appName,
    required String permission,
    required String accountName,
    Function(bool)? onAction,
  }) async {
    // Check if notifications are enabled
    if (!isNotificationEnabled.value) return null;

    final l10n = AppLocalizations.of(context)!;
    final translatedPermission = translatePermission(context, permission);

    final title = l10n.permissionRequested;
    final body = l10n.unknownPermissionMessage(
      appName,
      translatedPermission,
      accountName,
    );

    final notificationId = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    // Store callback if provided
    if (onAction != null) {
      _permissionCallbacks[notificationId] = onAction;
    }

    await showNotificationWithActions(
      id: notificationId,
      title: title,
      body: body,
      actions: [
        NotificationAction(id: 'reject', title: l10n.reject),
        NotificationAction(id: 'authorize', title: l10n.authorize),
      ],
      payload: 'permission_request',
    );

    return notificationId;
  }

  Future<void> showNotificationWithActions({
    required int id,
    required String title,
    required String body,
    required List<NotificationAction> actions,
    String? payload,
  }) async {
    if (!_hasPermission) return;

    // Android notification with actions
    final androidDetails = AndroidNotificationDetails(
      _permissionChannelId,
      _permissionChannelName,
      channelDescription: _permissionChannelDescription,
      importance: Importance.high,
      priority: Priority.high,
      actions: actions
          .map(
            (action) => AndroidNotificationAction(
              action.id,
              action.title,
              showsUserInterface: true,
            ),
          )
          .toList(),
    );

    // Darwin (iOS/macOS) notification with actions
    final darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      categoryIdentifier: 'permission_category',
    );

    // Linux notification with actions
    final linuxDetails = LinuxNotificationDetails(
      actions: actions
          .map(
            (action) =>
                LinuxNotificationAction(key: action.id, label: action.title),
          )
          .toList(),
    );

    // Windows notification details
    const windowsDetails = WindowsNotificationDetails();

    final notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
      macOS: darwinDetails,
      linux: linuxDetails,
      windows: windowsDetails,
    );

    await _notifications.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: notificationDetails,
      payload: payload,
    );
  }

  Future<void> showNotification({
    required String title,
    required String body,
    String? payload,
  }) async {
    if (!isNotificationEnabled.value || !_hasPermission) return;

    const androidDetails = AndroidNotificationDetails(
      _permissionChannelId,
      _permissionChannelName,
      channelDescription: _permissionChannelDescription,
      importance: Importance.high,
      priority: Priority.high,
    );

    const darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    const linuxDetails = LinuxNotificationDetails();

    const windowsDetails = WindowsNotificationDetails();

    const notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
      macOS: darwinDetails,
      linux: linuxDetails,
      windows: windowsDetails,
    );

    await _notifications.show(
      id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title: title,
      body: body,
      notificationDetails: notificationDetails,
      payload: payload,
    );
  }

  Future<void> cancelNotification(int id) async {
    await _notifications.cancel(id: id);
    // Also remove any stored callback for this notification
    _permissionCallbacks.remove(id);
  }

  Future<void> cancelAllNotifications() async {
    await _notifications.cancelAll();
  }
}
