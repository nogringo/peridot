import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/services/tray_service.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/secure_storage.dart';

/// Shows the user the requests that wait for them, and goes back to the page
/// they were on once they answered them all.
///
/// On a computer, a request that comes while they are in another app brings
/// the window forward by itself, without taking the keyboard from that app.
/// The window then gives the keyboard back to it, and goes back where it was:
/// behind it, minimized or hidden. While they are in Peridot, or a dialog is
/// open, the page does not change: a banner tells them.
class RequestWindow {
  static late RequestWindow to;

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

  /// When the page, or else the window, first moved to show a request, null
  /// once the user went to another page than the requests.
  DateTime? _movedAt;

  /// The page that the requests replaced, empty when there was none yet, null
  /// when they replaced none.
  RouteMatchList? _returnTo;

  /// Where the window was when it first came forward, to put it back.
  WindowPlace? _raisedFrom;

  /// Counts the requests shown, to tell that one came during a query.
  int _shown = 0;

  RequestWindow({
    required this.repository,
    required this.router,
    required this.tray,
  });

  Future<RequestWindow> init() async {
    isEnabled.value = await secureStorage.read(key: _enabledKey) != 'false';
    if (TrayService.isSupported) repository.newPendingRequests.listen(show);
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
    if (tray.isWindowFocused) return;

    // the page would open under the dialog
    var hasMoved =
        !_isDialogOpen && _goTo(AppRoutes.pendingRequest(request.key));
    if (tray.raiseWindow() case final place?) {
      _movedAt ??= DateTime.now();
      _raisedFrom ??= place;
      hasMoved = true;
    }
    if (hasMoved) lockAnswers();
  }

  /// Shows [requests] to the user, who asked for them.
  void open(List<BunkerRequest> requests) {
    _goTo(switch (requests) {
      [final request] => AppRoutes.pendingRequest(request.key),
      _ => AppRoutes.requests,
    });
    // Allow can come right under a double click.
    lockAnswers();
  }

  bool get _isDialogOpen {
    var isOpen = false;
    // stops at the first route, without popping it
    router.routerDelegate.navigatorKey.currentState?.popUntil((route) {
      isOpen = route is PopupRoute;
      return true;
    });
    return isOpen;
  }

  /// Returns whether the page changes: not when it shows the requests already.
  bool _goTo(String location) {
    final current = router.routerDelegate.currentConfiguration;
    if (_returnTo != null || AppRoutes.showsPendingRequests(current.uri)) {
      return false;
    }
    _movedAt = DateTime.now();
    _returnTo = current;
    router.go(location);
    return true;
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
    _movedAt = null;
    _returnTo = null;
    _raisedFrom = null;
  }

  Future<void> _onRequestsChanged() async {
    final movedAt = _movedAt;
    if (movedAt == null) return;
    final shown = _shown;
    if (await _hasRequestsWaitingAt(movedAt) ||
        shown != _shown ||
        movedAt != _movedAt) {
      return;
    }

    final returnTo = _returnTo;
    final raisedFrom = _raisedFrom;
    _forget();
    if (returnTo != null && returnTo.isNotEmpty) {
      // the link of an app to connect is only in the extra
      router.go(returnTo.uri.toString(), extra: returnTo.extra);
    }
    if (raisedFrom != null) await tray.lowerWindow(raisedFrom);
  }

  /// Leaves out the requests that had expired by [time], which would keep the
  /// user here. Not those that expired since: they may be reading one.
  Future<bool> _hasRequestsWaitingAt(DateTime time) async {
    for (final app in repository.bunker.apps) {
      // the newest expires last
      final newest = await repository.requestLog.find(
        RequestQuery(appId: app.id, status: BunkerRequestStatus.pending),
        limit: 1,
      );
      if (newest.any((request) => !request.isExpiredAt(time))) return true;
    }
    return false;
  }
}
