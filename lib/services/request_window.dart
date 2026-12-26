import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/services/tray_service.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/secure_storage.dart';

/// Brings the window to a request that waits for the user, without taking
/// the keyboard from the app they are in. Once they answered every request,
/// the window goes back to the page it showed, gives the keyboard back to
/// that app, and goes back where it was: behind it, minimized or hidden.
class RequestWindow {
  /// Null where there is no window to bring forward.
  static RequestWindow? to;

  /// Allow and Reject wait [lockDuration] once the window or the page changed
  /// by itself, so that a click meant for another app does not answer. See
  /// [lockAnswers].
  static final answersLocked = ValueNotifier(false);
  static const lockDuration = Duration(seconds: 1);

  static Timer? _unlockTimer;

  static const _enabledKey = 'show_window_on_request';

  final Repository repository;
  final GoRouter router;
  final TrayService tray;

  final isEnabled = ValueNotifier(true);

  /// Moved to a request, and the user stayed on the requests since.
  bool _hasNavigated = false;

  /// The page shown before [_hasNavigated], null when there was none yet.
  RouteMatchList? _returnTo;

  /// Where the window was when it first came forward, to put it back.
  WindowPlace? _raisedFrom;

  bool get _hasMoved => _hasNavigated || _raisedFrom != null;

  /// Counts the requests shown, to tell that one came during a query.
  int _shown = 0;

  RequestWindow({
    required this.repository,
    required this.router,
    required this.tray,
  });

  Future<RequestWindow> init() async {
    isEnabled.value = await secureStorage.read(key: _enabledKey) != 'false';
    repository.newPendingRequests.listen(show);
    repository.requestLog.addListener(_onRequestsChanged);
    router.routerDelegate.addListener(_onLocationChanged);
    return this;
  }

  Future<void> setEnabled(bool enabled) async {
    isEnabled.value = enabled;
    await secureStorage.write(key: _enabledKey, value: '$enabled');
  }

  @visibleForTesting
  void show(BunkerRequest request) {
    if (!isEnabled.value) return;
    if (repository.bunker.appWithId(request.appId) == null) return;
    _shown++;

    var hasMoved = false;
    final current = router.routerDelegate.currentConfiguration;
    if (!_hasNavigated && !AppRoutes.showsPendingRequests(current.uri)) {
      _hasNavigated = true;
      _returnTo = current.isEmpty ? null : current;
      router.go(AppRoutes.pendingRequest(request.key));
      hasMoved = true;
    }
    if (tray.raiseWindow() case final place?) {
      _raisedFrom ??= place;
      hasMoved = true;
    }
    if (hasMoved) lockAnswers();
  }

  static void lockAnswers() {
    answersLocked.value = true;
    _unlockTimer?.cancel();
    _unlockTimer = Timer(lockDuration, () => answersLocked.value = false);
  }

  void _onLocationChanged() {
    final location = router.routerDelegate.currentConfiguration.uri;
    if (AppRoutes.showsPendingRequests(location)) return;
    _forget();
  }

  void _forget() {
    _hasNavigated = false;
    _returnTo = null;
    _raisedFrom = null;
  }

  Future<void> _onRequestsChanged() async {
    if (!_hasMoved) return;
    final shown = _shown;
    if (await _hasPendingRequests() || shown != _shown || !_hasMoved) return;

    final returnTo = _returnTo;
    final raisedFrom = _raisedFrom;
    _forget();
    if (returnTo != null) {
      // the link of an app to connect is only in the extra
      router.go(returnTo.uri.toString(), extra: returnTo.extra);
    }
    if (raisedFrom != null) await tray.lowerWindow(raisedFrom);
  }

  Future<bool> _hasPendingRequests() async {
    for (final app in repository.bunker.apps) {
      final count = await repository.requestLog.count(
        RequestQuery(appId: app.id, status: BunkerRequestStatus.pending),
      );
      if (count > 0) return true;
    }
    return false;
  }
}
