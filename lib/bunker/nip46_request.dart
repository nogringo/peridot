import 'dart:convert';

import 'package:dostr_core/dostr_core.dart';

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

class Nip46Request {
  final String id;
  final Nip46Commands command;
  final List<String> params;
  final String appPubkey;
  final String bunkerPubkey;
  final bool useNip44;

  /// The message as the app sent it, before the bunker changes its [params],
  /// such as to remove a client tag. Null for a request saved before it was kept.
  final String? raw;

  /// The method, with the kind for `sign_event`, such as `sign_event:1`.
  String get commandString => command == Nip46Commands.signEvent
      ? '${command.method}:${jsonDecode(params.first)['kind']}'
      : command.method;

  Nip46Request({
    required this.id,
    required this.command,
    required this.params,
    required this.appPubkey,
    required this.bunkerPubkey,
    required this.useNip44,
    this.raw,
  });

  /// This request without the client tags of its event to sign, see
  /// `App.removeClientTag`. It keeps [raw], the message as the app sent it.
  Nip46Request withoutClientTag() {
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

  /// This request with the params of [raw], or as it is when [raw] was not
  /// kept. Throws when [raw] cannot be read.
  Nip46Request asSent() => switch (raw) {
    final raw? => _withParams(paramsOfMessage(jsonDecode(raw) as Map)),
    null => this,
  };

  Nip46Request _withParams(List<String> params) => Nip46Request(
    id: id,
    command: command,
    params: params,
    appPubkey: appPubkey,
    bunkerPubkey: bunkerPubkey,
    useNip44: useNip44,
    raw: raw,
  );

  factory Nip46Request.fromJson(Map<String, dynamic> json) {
    final params = json['params'] as List?;
    final request = Nip46Request(
      id: json['id'],
      command: Nip46Commands.fromMethod(json['command'])!,
      params: List<String>.from(params ?? const []),
      appPubkey: json['appPubkey'],
      bunkerPubkey: json['bunkerPubkey'],
      useNip44: json['useNip44'],
      raw: json['raw'],
    );
    if (params != null) return request;
    final sent = request.asSent();
    return json['withoutClientTag'] == true ? sent.withoutClientTag() : sent;
  }

  /// How [toJson] keeps [params]: an event can be large, and [raw] already
  /// holds it.
  Map<String, Object> _paramsToJson() {
    bool hasParamsOf(Nip46Request other) =>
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
      'appPubkey': appPubkey,
      'bunkerPubkey': bunkerPubkey,
      'useNip44': useNip44,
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
String? eventIdOf(Nip46Request request, {required String pubkey}) {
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
