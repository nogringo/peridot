import 'dart:convert';

import 'package:dostr_core/dostr_core.dart';
import 'package:peridot/bunker/app_request.dart';

/// A request the bunker could decrypt, before its method and params are checked.
class Nip46Message {
  final String id;
  final String method;
  final List<String> params;
  final Nip46Origin origin;

  /// The decrypted content, as the app sent it.
  final String raw;

  Nip46Message({
    required this.id,
    required this.method,
    required this.params,
    required this.origin,
    required this.raw,
  });
}

Future<Nip46Message?> decryptNip46Message({
  required Map<String, NostrSigner> signers,
  required Nip01Event event,
}) async {
  final targetPubkey = event.getFirstTag("p");
  if (targetPubkey == null) return null;

  final signer = signers[targetPubkey];
  if (signer == null) return null;

  String decryptedContent;
  bool usedNip44 = true;

  try {
    decryptedContent = await signer.decryptNip44(
      ciphertext: event.content,
      senderPubkey: event.pubkey,
    );
  } catch (_) {
    try {
      // ignore: deprecated_member_use
      decryptedContent = await signer.decryptNip04(
        ciphertext: event.content,
        senderPubkey: event.pubkey,
      );
      usedNip44 = false;
    } catch (_) {
      return null;
    }
  }

  try {
    final request = jsonDecode(decryptedContent);
    if (request is! Map) return null;

    final id = request['id'];
    final method = request['method'];
    if (id is! String || method is! String) return null;

    return Nip46Message(
      id: id,
      method: method,
      params: paramsOfMessage(request),
      origin: Nip46Origin(
        appPubkey: event.pubkey,
        bunkerPubkey: targetPubkey,
        useNip44: usedNip44,
      ),
      raw: decryptedContent,
    );
  } on FormatException {
    return null;
  }
}

/// The request of [message] to the app of [appId]. Throws a [FormatException]
/// when the bunker cannot run it.
AppRequest toAppRequest(Nip46Message message, {required String appId}) {
  final command = Nip46Commands.fromMethod(message.method);
  if (command == null) {
    throw FormatException('unsupported method ${message.method}');
  }

  checkParams(command, message.params);

  return AppRequest(
    id: message.id,
    appId: appId,
    origin: message.origin,
    command: command,
    params: message.params,
    raw: message.raw,
  );
}

/// Throws a [FormatException] when [command] cannot run with [params].
void checkParams(Nip46Commands command, List<String> params) {
  switch (command) {
    case Nip46Commands.signEvent:
      _checkUnsignedEvent(params.firstOrNull);
    case Nip46Commands.nip04Encrypt ||
        Nip46Commands.nip04Decrypt ||
        Nip46Commands.nip44Encrypt ||
        Nip46Commands.nip44Decrypt:
      if (params.length < 2) {
        throw FormatException('${command.method} expects a pubkey and a text');
      }
    case Nip46Commands.connect ||
        Nip46Commands.ping ||
        Nip46Commands.getPublicKey ||
        Nip46Commands.switchRelays ||
        Nip46Commands.logout:
      break;
  }
}

/// The permissions of a comma-separated [perms], such as `sign_event:1,ping`.
List<String> splitPermissions(String? perms) => [
  for (final permission in (perms ?? '').split(','))
    if (permission.trim().isNotEmpty) permission.trim(),
];

/// The permissions a `connect` asks for, its third param.
List<String> connectRequestedPermissions(List<String> connectParams) =>
    splitPermissions(connectParams.elementAtOrNull(2));

/// The client metadata, the fourth param of a `connect`.
({String? name, String? url, String? image}) connectClientMetadata(
  List<String> connectParams,
) {
  final Object? decoded;
  try {
    decoded = jsonDecode(connectParams.elementAtOrNull(3) ?? '');
  } on FormatException {
    return (name: null, url: null, image: null);
  }

  String? field(String key) {
    final value = decoded is Map ? decoded[key] : null;
    return value is String && value.trim().isNotEmpty ? value.trim() : null;
  }

  return (name: field('name'), url: field('url'), image: field('image'));
}

void _checkUnsignedEvent(String? json) {
  Object? event;
  try {
    event = json == null ? null : jsonDecode(json);
  } on FormatException {
    event = null;
  }

  if (event is! Map) {
    throw FormatException('sign_event expects an event as first param');
  }
  if (event['kind'] is! int) {
    throw FormatException('the event to sign has no kind');
  }
  if (event['content'] case final content? when content is! String) {
    throw FormatException('the event content must be a string');
  }
  if (event['created_at'] case final createdAt? when createdAt is! int) {
    throw FormatException('the event created_at must be an integer');
  }
  if (event['tags'] case final tags?
      when tags is! List ||
          tags.any((tag) => tag is! List || tag.any((v) => v is! String))) {
    throw FormatException('the event tags must be lists of strings');
  }
}
