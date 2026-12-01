import 'dart:convert';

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
  });

  factory Nip46Request.fromJson(Map<String, dynamic> json) {
    return Nip46Request(
      id: json['id'],
      command: Nip46Commands.fromMethod(json['command'])!,
      params: List<String>.from(json['params']),
      appPubkey: json['appPubkey'],
      bunkerPubkey: json['bunkerPubkey'],
      useNip44: json['useNip44'],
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
    };
  }
}
