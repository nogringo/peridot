import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/services/android_signer.dart';
import 'package:peridot/services/app_lock.dart';
import 'package:peridot/services/tray_service.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/secure_storage.dart';
import 'package:peridot/utils/system_localizations.dart';

/// The notification of an app, for all its requests that wait for the user.
class _AppNotification {
  int pendingCount = 0;

  /// When it last alerted the user, null once they answered a request since.
  DateTime? alertedAt;

  /// Shows the requests that came since, without alerting.
  Timer? update;

  /// Opens the requests of the app on a tap.
  String? lastRequestKey;
}

class NotificationService {
  static late final NotificationService to;

  /// How long the new requests of an app stay quiet once one alerted the user,
  /// unless they answer.
  static const quietDuration = Duration(minutes: 1);

  /// Leaves the time to read a banner, which an update can close.
  static const updateDelay = Duration(seconds: 5);

  final DateTime Function() _clock;

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  // Notification channel constants (system-level, not user-facing in app)
  static const String _permissionChannelId = 'permission_channel';
  static const String _permissionChannelName = 'Permission Notifications';
  static const String _permissionChannelDescription =
      'Notifications for permission requests';
  static const String _defaultActionName = 'Open notification';

  /// By [App.id], those of the apps whose requests wait for the user.
  final Map<String, _AppNotification> _appNotifications = {};

  // Linux shows a notification twice when the second call does not wait
  Future<void> _lastCall = Future.value();

  bool _isRecountQueued = false;

  Future<void> Function(String requestKey)? _openRequest;

  /// The request of the last notification tapped.
  String? _tappedRequest;

  // Observable for notification enabled state
  final isNotificationEnabled = ValueNotifier(true);

  NotificationService({this._clock = DateTime.now});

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
    );

    return this;
  }

  /// Shows one notification for each app of [repository] whose requests start
  /// to wait for the user, until they answered them all. A burst of requests
  /// alerts once, see [quietDuration].
  void notifyRequests(Repository repository, {AndroidSigner? androidSigner}) {
    // Android may still show those of the last run
    for (final app in repository.bunker.apps) {
      if (app.connection is Nip46Connection) {
        _appNotifications[app.id] = _AppNotification();
      }
    }
    _recountRequests(repository);
    repository.requestLog.addListener(() => _recountRequests(repository));

    bool canNotify() =>
        isNotificationEnabled.value &&
        _hasPermission &&
        !_isInFront(androidSigner);

    repository.newPendingRequests.listen((request) {
      // an Android app already opened Peridot for its request
      if (request.originalRequest.origin is Nip55Origin) return;
      if (!canNotify()) return;

      final appId = request.appId;
      final notification = _appNotifications.putIfAbsent(
        appId,
        _AppNotification.new,
      )..lastRequestKey = request.key;
      final now = _clock();
      if (notification.alertedAt case final alertedAt?
          when now.difference(alertedAt) < quietDuration) {
        notification.update ??= Timer(updateDelay, () {
          notification.update = null;
          if (canNotify()) _showRequests(repository, appId, alerts: false);
        });
        return;
      }
      notification
        ..alertedAt = now
        ..update?.cancel()
        ..update = null;
      _showRequests(repository, appId, alerts: true);
    });
  }

  /// Whether the user sees the requests come in Peridot itself.
  static bool _isInFront(AndroidSigner? androidSigner) =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      !(AppLock.to?.isLocked ?? false) &&
      !(androidSigner?.isOpen ?? false);

  static RequestQuery _pendingRequestsOf(String appId) =>
      RequestQuery(appId: appId, status: BunkerRequestStatus.pending);

  static int _notificationId(String appId) =>
      ByteData.sublistView(
        Uint8List.fromList(sha256.convert(utf8.encode(appId)).bytes),
      ).getUint32(0) &
      0x7fffffff;

  void _enqueue(Future<void> Function() call) {
    _lastCall = _lastCall.then((_) => call()).catchError((Object error) {
      debugPrint('Notification failed: $error');
    });
  }

  void _recountRequests(Repository repository) {
    if (_isRecountQueued) return;
    _isRecountQueued = true;
    _enqueue(() async {
      _isRecountQueued = false;
      for (final MapEntry(key: appId, value: notification)
          in _appNotifications.entries.toList()) {
        final count = await repository.requestLog.count(
          _pendingRequestsOf(appId),
        );
        if (count == 0) {
          notification.update?.cancel();
          _appNotifications.remove(appId);
          await _cancel(appId);
          continue;
        }
        if (count < notification.pendingCount) notification.alertedAt = null;
        notification.pendingCount = count;
      }
    });
  }

  Future<void> _cancel(String appId) {
    // Without an MSIX package, Windows can only remove them all
    final removesAll =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
    if (!removesAll) return _notifications.cancel(id: _notificationId(appId));
    return _appNotifications.isEmpty
        ? _notifications.cancelAll()
        : Future.value();
  }

  void _showRequests(
    Repository repository,
    String appId, {
    required bool alerts,
  }) => _enqueue(() async {
    final notification = _appNotifications[appId];
    final app = repository.bunker.appWithId(appId);
    if (notification == null || app == null) return;
    final count = await repository.requestLog.count(_pendingRequestsOf(appId));
    if (count == 0) return;
    notification.pendingCount = count;

    final l10n = systemLocalizations();
    await _notifications.show(
      id: _notificationId(appId),
      title: app.name ?? l10n.unnamedApp,
      body: l10n.pendingRequestsCount(count),
      notificationDetails: _details(alerts: alerts),
      payload: notification.lastRequestKey,
    );
  });

  static NotificationDetails _details({required bool alerts}) {
    final darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: alerts,
      interruptionLevel: alerts ? null : InterruptionLevel.passive,
    );
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _permissionChannelId,
        _permissionChannelName,
        channelDescription: _permissionChannelDescription,
        importance: Importance.high,
        priority: Priority.high,
        onlyAlertOnce: !alerts,
      ),
      iOS: darwinDetails,
      macOS: darwinDetails,
      linux: LinuxNotificationDetails(suppressSound: !alerts),
      windows: WindowsNotificationDetails(
        audio: alerts ? null : WindowsNotificationAudio.silent(),
      ),
      web: WebNotificationDetails(renotify: alerts, isSilent: !alerts),
    );
  }

  /// Shows with [router] what waits for the user in the app of each
  /// notification they tap, starting with the one that opened Peridot: its
  /// request, or its page when there are several.
  Future<void> openTappedRequests(
    Repository repository,
    GoRouter router,
  ) async {
    _openRequest = (requestKey) async {
      final request = await repository.requestLog.get(requestKey);
      if (request == null) return;
      final pending = await repository.requestLog.find(
        _pendingRequestsOf(request.appId),
        limit: 2,
      );
      if (pending.isEmpty) return;
      AppRoutes.showOnTop(
        router,
        pending.length == 1
            ? AppRoutes.pendingRequest(pending.single.key)
            : AppRoutes.manageApp(request.appId),
      );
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
    if (response.notificationResponseType !=
        NotificationResponseType.selectedNotification) {
      return;
    }
    TrayService.to.showWindow();
    _openRequestOf(response);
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
}
