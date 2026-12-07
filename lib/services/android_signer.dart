import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';

/// An app of this device, as it presents itself.
class AndroidAppInfo {
  final String package;
  final String name;
  final Uint8List icon;

  AndroidAppInfo._fromMap(Map<Object?, Object?> map)
    : package = map['package'] as String,
      name = map['name'] as String,
      icon = map['icon'] as Uint8List;
}

/// A request of an Android app that opened Peridot and waits for the answer.
class AndroidCall {
  final Nip55Call request;

  /// The [nip55Permissions] of a login.
  final List<String> permissions;

  final _answer = Completer<Nip55Answer>();

  /// Null until the app is connected.
  AppRequest? _opened;
  bool _waitsForUser = false;
  bool _isAnswered = false;

  AndroidCall(this.request, {this.permissions = const []});

  bool get _isGetPublicKey => request.type == 'get_public_key';

  /// The user must connect the app first.
  bool get isLogin => _opened == null;

  /// The only account a login can be for, null when the user picks it.
  String? get account =>
      _isGetPublicKey ? null : Nip55Transport.accountOf(request);

  /// The request to show the user, as the log knows it.
  String? get requestKey => _opened?.key;
}

/// Answers the Android apps that sign with Peridot, see NIP-55. Those that
/// opened it wait for the user, one after the other.
class AndroidSigner extends Controller {
  static const _channel = MethodChannel('peridot/nip55');

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  final Repository repository;
  final List<AndroidCall> _calls = [];
  late final StreamSubscription<void> _pendingSub;
  final _networks = StreamController<void>.broadcast();
  final _links = StreamController<String>();

  /// An app shows Peridot in its own task, for its calls only.
  bool isOpen = false;

  AndroidSigner(this.repository) {
    _pendingSub = repository.newPendingRequests.listen((pending) {
      for (final call in _calls) {
        if (call.requestKey == pending.key) call._waitsForUser = true;
      }
      update();
    });
  }

  /// Emits each time Android connects to a network, while the service of
  /// [runInBackground] runs.
  Stream<void> get networks => _networks.stream;

  /// The nostrconnect:// links that the user opens with Peridot, starting with
  /// those that came before the only listener.
  Stream<String> get links => _links.stream;

  /// The call to show the user, null while there is nothing to ask them.
  AndroidCall? get current =>
      _calls.where((call) => call.isLogin || call._waitsForUser).firstOrNull;

  /// The bunker still runs a call that the user answered.
  bool get isAnswering => _calls.any((call) => call._isAnswered);

  /// Takes the calls, starting with those that started Peridot.
  Future<void> listen() async {
    _channel.setMethodCallHandler(_onMethodCall);
    await _channel.invokeMethod<void>('ready');
  }

  Future<Object?> _onMethodCall(MethodCall message) async {
    switch (message.method) {
      case 'close':
        close();
        return null;
      case 'connect':
        _networks.add(null);
        return null;
      case 'link':
        _links.add((message.arguments as Map)['link'] as String);
        return null;
    }

    final arguments = (message.arguments as Map).cast<String, String?>();
    final request = Nip55Call(
      connection: Nip55Connection(
        package: arguments['package']!,
        certificate: arguments['certificate']!,
      ),
      type: arguments['type'] ?? '',
      payload: arguments['payload'] ?? '',
      pubkey: arguments['pubkey'],
      currentUser: arguments['currentUser'],
    );
    final answer = switch (message.method) {
      'query' => await repository.bunker.nip55.query(request),
      'open' => await open(
        AndroidCall(
          request,
          permissions: nip55Permissions(arguments['permissions']),
        ),
      ),
      _ => throw MissingPluginException(),
    };
    return switch (answer) {
      null => null,
      Nip55Answer(:final result?, :final event) => {
        'result': result,
        // what it was called before, which some apps still read
        'signature': result,
        'event': ?event,
      },
      _ => {'rejected': 'true'},
    };
  }

  /// Shows [call] to the user, unless the rules of its app decide it.
  Future<Nip55Answer> open(AndroidCall call) {
    isOpen = true;
    _calls.add(call);
    if (!call._isGetPublicKey) _hand(call);
    update();
    return call._answer.future;
  }

  /// Gives [call] to the bunker, or leaves it to a login when its app is not
  /// connected.
  void _hand(AndroidCall call) {
    final ({AppRequest request, Future<Nip55Answer> answer})? opened;
    try {
      opened = repository.bunker.nip55.open(call.request);
    } on FormatException {
      return refuse(call);
    }
    if (opened == null) {
      if (!repository.usersPubkeys.contains(call.account)) refuse(call);
      return;
    }
    call._opened = opened.request;
    opened.answer.then((answer) => _finish(call, answer));
  }

  /// Connects the app of [call] to [userPubkey], see
  /// [Bunker.connectAndroidApp], then goes on with what it asked for.
  void connect(
    AndroidCall call, {
    required String userPubkey,
    AndroidAppInfo? info,
    List<Rule> rules = const [],
  }) {
    final app = repository.bunker.connectAndroidApp(
      connection: call.request.connection,
      userPubkey: userPubkey,
      name: info?.name,
      rules: rules,
    );
    if (info != null) repository.setAppImage(app.id, info.icon).ignore();

    if (call._isGetPublicKey) _finish(call, Nip55Answer(userPubkey));
    for (final waiting in [..._calls]) {
      if (waiting.isLogin && !waiting._isGetPublicKey) _hand(waiting);
    }
    update();
  }

  void refuse(AndroidCall call) => _finish(call, const Nip55Answer.rejected());

  /// Moves on to the next call: the user answered [call], which the bunker may
  /// still have to run.
  void hide(AndroidCall call) {
    call
      .._waitsForUser = false
      .._isAnswered = true;
    update();
  }

  /// The app no longer shows Peridot, nor waits for the answers.
  void close() {
    for (final call in [..._calls]) {
      if (call._opened case final opened?) {
        repository.bunker.nip55.cancel(opened);
      }
      refuse(call);
    }
    isOpen = false;
    update();
  }

  void _finish(AndroidCall call, Nip55Answer answer) {
    if (!_calls.remove(call)) return;
    call._answer.complete(answer);
    update();
  }

  @override
  void dispose() {
    _pendingSub.cancel();
    _networks.close();
    _links.close();
    super.dispose();
  }

  /// Null when [package] is not installed.
  static Future<AndroidAppInfo?> appInfo(String package) async {
    final map = await _channel.invokeMapMethod<Object?, Object?>(
      'app',
      package,
    );
    return map == null ? null : AndroidAppInfo._fromMap(map);
  }

  /// Copies [secret], which Android then hides in its preview of the clipboard.
  static Future<void> copySecret(String secret) =>
      _channel.invokeMethod<void>('copySecret', secret);

  /// Keeps Peridot running once its activities are closed, and starts it with
  /// the device, until it is called with false.
  static Future<void> runInBackground(bool isNeeded) =>
      _channel.invokeMethod<void>('runInBackground', isNeeded);

  /// The signer apps of this device, without Peridot.
  static Future<List<AndroidAppInfo>> otherSignerApps() async {
    final apps = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'signerApps',
    );
    return [for (final app in apps ?? const []) AndroidAppInfo._fromMap(app)];
  }
}
