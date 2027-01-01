import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/services/request_window.dart';

/// Shows the app of each nostrconnect:// link that the user opens with
/// Peridot. Nothing connects until they accept it: any web page can open a
/// link.
class NostrConnectLinks {
  static const _channel = MethodChannel('peridot/links');

  final Repository repository;
  final GoRouter router;

  /// The link opened while there was no account, shown once the user added one
  /// and left the pages that add it.
  String? _waiting;

  NostrConnectLinks(this.repository, this.router) {
    router.routerDelegate.addListener(_openWaiting);
  }

  /// Takes the links of a desktop. Linux and Windows give the one that started
  /// Peridot in its [arguments], macOS once it is asked for.
  Future<void> listen(List<String> arguments) async {
    _channel.setMethodCallHandler((call) async => open(call.arguments));
    arguments.forEach(open);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS) {
      final waiting = await _channel.invokeListMethod<String>('ready');
      waiting?.forEach(open);
    }
  }

  void open(String link) {
    if (!link.startsWith('nostrconnect://')) return;
    _waiting = repository.usersPubkeys.isEmpty ? link : null;
    if (_waiting != null) return;
    RequestWindow.lockAnswers();
    AppRoutes.showOnTop(router, AppRoutes.addApplication, extra: link);
  }

  void _openWaiting() {
    final link = _waiting;
    if (link == null || repository.usersPubkeys.isEmpty) return;
    final location = router.routerDelegate.currentConfiguration.uri;
    if (location.path != AppRoutes.applications) return;
    _waiting = null;
    // the router is still going to the applications
    scheduleMicrotask(() => open(link));
  }
}
