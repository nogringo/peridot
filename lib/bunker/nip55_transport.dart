import 'dart:async';
import 'dart:convert';

import 'package:dostr_nip19/dostr_nip19.dart';
import 'package:peridot/bunker/app.dart';
import 'package:peridot/bunker/app_connection.dart';
import 'package:peridot/bunker/app_request.dart';
import 'package:peridot/bunker/nip46_parser.dart';
import 'package:peridot/utils/generate_secret.dart';

/// A request of an Android app, as it comes over NIP-55.
class Nip55Call {
  /// The app, as Android tells it rather than the app itself.
  final Nip55Connection connection;

  /// The method, such as `sign_event`.
  final String type;

  /// The event to sign, or the text to encrypt or to decrypt.
  final String payload;

  /// The other party of an encryption or a decryption.
  final String? pubkey;

  /// The account the app is logged in with. Older clients send an npub.
  final String? currentUser;

  const Nip55Call({
    required this.connection,
    required this.type,
    required this.payload,
    this.pubkey,
    this.currentUser,
  });
}

/// What an Android app gets back.
class Nip55Answer {
  /// The signature or the text, null when the request is refused.
  final String? result;

  /// The json of the signed event, for a `sign_event`.
  final String? event;

  const Nip55Answer(String this.result, {this.event});

  const Nip55Answer.rejected() : result = null, event = null;

  bool get isRejected => result == null;
}

/// Carries the requests of the apps of this Android device to the bunker, and
/// its answers back. It decides nothing: the bunker does, with the rules of
/// the app.
class Nip55Transport {
  /// The apps of the bunker, as they are now. Call [refresh] once they changed.
  final List<App> _apps;

  /// Gets each request of [open], with its app.
  final Future<void> Function(AppRequest request, App app) _onRequest;

  /// Gets each request of [query], with its app. Returns whether it answered
  /// the request, which it does not when the user must decide.
  final Future<bool> Function(AppRequest request, App app) _onSilentRequest;

  /// Gets each request whose app stopped waiting for the answer.
  final void Function(AppRequest request) _onAbandoned;

  /// The requests whose app waits for the answer, by [AppRequest.id].
  final Map<String, ({AppRequest request, Completer<Nip55Answer> answer})>
  _waiting = {};

  // the others, such as logout, are for the session of a NIP-46 app
  static const _commands = {
    Nip46Commands.signEvent,
    Nip46Commands.nip04Encrypt,
    Nip46Commands.nip04Decrypt,
    Nip46Commands.nip44Encrypt,
    Nip46Commands.nip44Decrypt,
  };

  Nip55Transport({
    required this._apps,
    required this._onRequest,
    required this._onSilentRequest,
    required this._onAbandoned,
  });

  /// Answers [call] without the user, for the Content Resolver. Null when they
  /// must decide, and when [call] is for no app or no known method: the app
  /// then opens Peridot.
  Future<Nip55Answer?> query(Nip55Call call) async {
    final ({AppRequest request, App app})? read;
    try {
      read = _read(call);
    } on FormatException {
      return const Nip55Answer.rejected();
    }
    if (read == null) return null;

    final answer = _wait(read.request);
    if (await _onSilentRequest(read.request, read.app)) return answer;
    _waiting.remove(read.request.id);
    return null;
  }

  /// Hands [call] to the bunker, for an app that opened Peridot. The answer
  /// may wait for the user: [cancel] the request if the app stops waiting.
  ///
  /// Null when [call] is for no app or no known method. Throws a
  /// [FormatException] when the bunker cannot run it.
  ({AppRequest request, Future<Nip55Answer> answer})? open(Nip55Call call) {
    final read = _read(call);
    if (read == null) return null;

    final answer = _wait(read.request);
    _onRequest(read.request, read.app).ignore();
    return (request: read.request, answer: answer);
  }

  /// Whether apps can ask for [method], such as `sign_event`.
  static bool supports(String method) =>
      _commands.contains(Nip46Commands.fromMethod(method));

  /// The account [call] is for, null when it has none or no known method.
  static String? accountOf(Nip55Call call) =>
      supports(call.type) ? _toHex(call.currentUser) : null;

  ({AppRequest request, App app})? _read(Nip55Call call) {
    final userPubkey = accountOf(call);
    if (userPubkey == null) return null;

    final appId = call.connection.appId(userPubkey);
    final app = _apps.where((app) => app.id == appId).firstOrNull;
    if (app == null) return null;

    final command = Nip46Commands.fromMethod(call.type)!;
    final params = command == Nip46Commands.signEvent
        ? [call.payload]
        : [_toHex(call.pubkey) ?? '', call.payload];
    checkParams(command, params);
    return (
      request: AppRequest(
        // not the one of the app, which may send none or the same one again
        id: generateSecret(),
        appId: app.id,
        origin: const Nip55Origin(),
        command: command,
        params: params,
      ),
      app: app,
    );
  }

  static String? _toHex(String? pubkey) => pubkey == null
      ? null
      : Npub.tryDecode(pubkey)?.pubkey ?? pubkey.toLowerCase();

  Future<Nip55Answer> _wait(AppRequest request) {
    final answer = Completer<Nip55Answer>();
    _waiting[request.id] = (request: request, answer: answer);
    return answer.future;
  }

  /// Whether the app of [request] still waits for the answer.
  bool isWaiting(AppRequest request) => _waiting.containsKey(request.id);

  /// Answers [request] with [result], as NIP-46 would, or refuses it without.
  void respond(AppRequest request, {String? result}) =>
      _waiting.remove(request.id)?.answer.complete(switch (result) {
        null => const Nip55Answer.rejected(),
        final event when request.command == Nip46Commands.signEvent =>
          Nip55Answer((jsonDecode(event) as Map)['sig'], event: event),
        final result => Nip55Answer(result),
      });

  /// Refuses [request], whose app stopped waiting for the answer.
  void cancel(AppRequest request) {
    if (!isWaiting(request)) return;
    respond(request);
    _onAbandoned(request);
  }

  /// Cancels the requests of the apps that are gone.
  void refresh() {
    final appIds = {for (final app in _apps) app.id};
    for (final (:request, answer: _) in [..._waiting.values]) {
      if (!appIds.contains(request.appId)) cancel(request);
    }
  }

  void dispose() {
    for (final (:request, answer: _) in [..._waiting.values]) {
      respond(request);
    }
  }
}

/// The permissions in the [json] that an app sends to log in, written as
/// NIP-46 does, such as `sign_event:1`.
List<String> nip55Permissions(String? json) {
  final Object? decoded;
  try {
    decoded = jsonDecode(json ?? '');
  } on FormatException {
    return const [];
  }
  return [
    if (decoded is List)
      for (final permission in decoded)
        ?switch (permission) {
          // a kind it cannot read must not widen the permission to every kind
          {'type': final String type, 'kind': final Object kind} =>
            int.tryParse('$kind') == null ? null : '$type:$kind',
          {'type': final String type} => type,
          _ => null,
        },
  ];
}
