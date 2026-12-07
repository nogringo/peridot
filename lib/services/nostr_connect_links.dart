import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/services/request_window.dart';

/// Shows the app of each nostrconnect:// link that the user opens with
/// Peridot. Nothing connects until they accept it: any web page can open a
/// link.
class NostrConnectLinks {
  static const _channel = MethodChannel('peridot/links');

  final GoRouter router;

  NostrConnectLinks(this.router);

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
    RequestWindow.lockAnswers();
    router.go(AppRoutes.addApplication, extra: link);
  }
}
