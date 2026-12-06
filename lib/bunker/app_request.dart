import 'dart:convert';

import 'package:dostr_core/dostr_core.dart';
import 'package:peridot/bunker/app_connection.dart';

enum Nip46Commands {
  connect('connect'),
  signEvent('sign_event'),
  ping('ping'),
  getPublicKey('get_public_key'),
  nip04Encrypt('nip04_encrypt'),
  nip04Decrypt('nip04_decrypt'),
  nip44Encrypt('nip44_encrypt'),
  nip44Decrypt('nip44_decrypt'),
  switchRelays('switch_relays'),
  logout('logout');

  final String method;

  const Nip46Commands(this.method);

  static Nip46Commands? fromMethod(String method) =>
      values.where((command) => command.method == method).firstOrNull;
}

/// How a request came to the bunker, which answers it the same way.
sealed class RequestOrigin {
  const RequestOrigin();

  /// Reads the origin in the [json] of a request.
  factory RequestOrigin.fromJson(Map<String, dynamic> json) =>
      json['origin'] == Nip55Origin.type
      ? const Nip55Origin()
      : Nip46Origin.fromJson(json);

  /// What the json of the request holds of it.
  Map<String, dynamic> toJson();
}

/// A request that came over relays (NIP-46).
final class Nip46Origin extends RequestOrigin {
  final String appPubkey;

  /// The key the app sent the request to, which answers it. Its account when
  /// it addressed the wrong one, see [Nip46Connection.listenOnUserPubkey].
  final String bunkerPubkey;

  final bool useNip44;

  const Nip46Origin({
    required this.appPubkey,
    required this.bunkerPubkey,
    required this.useNip44,
  });

  Nip46Origin.fromJson(Map<String, dynamic> json)
    : this(
        appPubkey: json['appPubkey'],
        bunkerPubkey: json['bunkerPubkey'],
        useNip44: json['useNip44'],
      );

  @override
  Map<String, dynamic> toJson() => {
    'appPubkey': appPubkey,
    'bunkerPubkey': bunkerPubkey,
    'useNip44': useNip44,
  };
}

/// A request of an app of this Android device (NIP-55), which waits for the
/// answer: once it stops, nobody can get it anymore.
final class Nip55Origin extends RequestOrigin {
  static const type = 'nip55';

  const Nip55Origin();

  @override
  Map<String, dynamic> toJson() => const {'origin': type};
}

class AppRequest {
  /// The app picks it over NIP-46, so two apps can send the same one.
  final String id;

  /// The `App.id` of the app it came to, which may since be deleted.
  final String appId;

  final RequestOrigin origin;
  final Nip46Commands command;
  final List<String> params;

  /// The message as the app sent it, before the bunker changes its [params],
  /// such as to remove a client tag. Null for a request saved before it was kept.
  final String? raw;

  /// The method, with the kind for `sign_event`, such as `sign_event:1`.
  String get commandString => command == Nip46Commands.signEvent
      ? '${command.method}:${jsonDecode(params.first)['kind']}'
      : command.method;

  AppRequest({
    required this.id,
    required this.appId,
    required this.origin,
    required this.command,
    required this.params,
    this.raw,
  });

  /// This request without the client tags of its event to sign, see
  /// `App.removeClientTag`. It keeps [raw], the message as the app sent it.
  AppRequest withoutClientTag() {
    if (command != Nip46Commands.signEvent) return this;
    final event = jsonDecode(params.first) as Map;
    final tags = event['tags'] as List? ?? const [];
    final kept = [
      for (final tag in tags)
        if (!isClientTag(tag as List)) tag,
    ];
    if (kept.length == tags.length) return this;
    event['tags'] = kept;
    return _withParams([jsonEncode(event), ...params.skip(1)]);
  }

  /// This request without the text it asks to encrypt, which [raw] holds too.
  AppRequest withoutText() => switch (command) {
    Nip46Commands.nip04Encrypt ||
    Nip46Commands.nip44Encrypt when params.length > 1 => AppRequest(
      id: id,
      appId: appId,
      origin: origin,
      command: command,
      params: [params.first, ''],
    ),
    _ => this,
  };

  /// This request with the params of [raw], or as it is when [raw] was not
  /// kept. Throws when [raw] cannot be read.
  AppRequest asSent() => switch (raw) {
    final raw? => _withParams(paramsOfMessage(jsonDecode(raw) as Map)),
    null => this,
  };

  AppRequest _withParams(List<String> params) => AppRequest(
    id: id,
    appId: appId,
    origin: origin,
    command: command,
    params: params,
    raw: raw,
  );

  /// Without [appId], which the json does not hold, a NIP-46 request came to
  /// the app with the key it was sent to.
  factory AppRequest.fromJson(Map<String, dynamic> json, {String? appId}) {
    final origin = RequestOrigin.fromJson(json);
    final params = json['params'] as List?;
    final request = AppRequest(
      id: json['id'],
      appId:
          appId ??
          switch (origin) {
            Nip46Origin(:final appPubkey, :final bunkerPubkey) =>
              Nip46Connection.idOf(appPubkey, bunkerPubkey),
            Nip55Origin() => throw FormatException('a request without app'),
          },
      origin: origin,
      command: Nip46Commands.fromMethod(json['command'])!,
      params: List<String>.from(params ?? const []),
      raw: json['raw'],
    );
    if (params != null) return request;
    final sent = request.asSent();
    return json['withoutClientTag'] == true ? sent.withoutClientTag() : sent;
  }

  /// How [toJson] keeps [params]: an event can be large, and [raw] already
  /// holds it.
  Map<String, Object> _paramsToJson() {
    bool hasParamsOf(AppRequest other) =>
        params.length == other.params.length &&
        params.indexed.every((param) => param.$2 == other.params[param.$1]);

    if (raw != null) {
      try {
        final sent = asSent();
        if (hasParamsOf(sent)) return const {};
        if (hasParamsOf(sent.withoutClientTag())) {
          return const {'withoutClientTag': true};
        }
      } catch (_) {
        // raw does not give them back
      }
    }
    return {'params': params};
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'command': command.method,
      ..._paramsToJson(),
      ...origin.toJson(),
      if (raw != null) 'raw': raw,
    };
  }
}

/// The params of a decrypted NIP-46 [message]. An app can send one as a JSON
/// object instead of a string, such as the event to sign.
List<String> paramsOfMessage(Map message) => switch (message['params']) {
  final List params => [
    for (final param in params) param is String ? param : jsonEncode(param),
  ],
  _ => [],
};

/// The NIP-89 tag that names the app an event was made with.
bool isClientTag(List tag) => tag.firstOrNull == 'client';

/// The id of the event that [request] asks [pubkey] to sign. Null for another
/// command, and for an event without a date, which gets it when signed.
String? eventIdOf(AppRequest request, {required String pubkey}) {
  if (request.command != Nip46Commands.signEvent) return null;
  try {
    final json = request.params.first;
    if ((jsonDecode(json) as Map)['created_at'] == null) return null;
    return eventToSign(json, pubkey: pubkey).id;
  } catch (_) {
    return null;
  }
}

/// The event that the [json] param of a `sign_event` asks [pubkey] to sign.
Nip01Event eventToSign(String json, {required String pubkey}) {
  final unsigned = jsonDecode(json) as Map;
  return Nip01Event(
    pubkey: pubkey,
    kind: unsigned['kind'],
    tags: [
      for (final tag in unsigned['tags'] ?? const []) List<String>.from(tag),
    ],
    content: unsigned['content'] ?? '',
    createdAt: unsigned['created_at'],
  );
}
