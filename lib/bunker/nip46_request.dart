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

  factory Nip46Request.fromJson(Map<String, dynamic> json) {
    return Nip46Request(
      id: json['id'],
      command: Nip46Commands.fromMethod(json['command'])!,
      params: List<String>.from(json['params']),
      appPubkey: json['appPubkey'],
      bunkerPubkey: json['bunkerPubkey'],
      useNip44: json['useNip44'],
      raw: json['raw'],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'command': command.method,
      'params': params,
      'appPubkey': appPubkey,
      'bunkerPubkey': bunkerPubkey,
      'useNip44': useNip44,
      if (raw != null) 'raw': raw,
    };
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
