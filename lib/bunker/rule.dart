import 'dart:convert';

import 'package:peridot/bunker/nip46_request.dart';

/// What a [Rule] does with the requests it matches. [ask] leaves them to the
/// user, even when the trust level of the app would run them.
enum RuleAction { allow, reject, ask }

/// A choice of the user for the requests of an app that meet all its
/// conditions. A condition left null, or [tags] left empty, matches anything.
///
/// The conditions tell rules apart: an app has one rule for each.
class Rule {
  final RuleAction action;

  /// Such as `sign_event`, see [Nip46Commands.method].
  final String method;

  /// The kind of the event to sign.
  final int? kind;

  /// The tags the event to sign has, each one exactly, among any others.
  final List<List<String>> tags;

  /// The exact content of the event to sign.
  final String? content;

  /// The other party of an encryption or a decryption.
  final String? pubkey;

  Rule({
    this.action = RuleAction.allow,
    required this.method,
    this.kind,
    List<List<String>> tags = const [],
    this.content,
    this.pubkey,
  }) : tags = List.unmodifiable([
         for (final tag in tags) List<String>.unmodifiable(tag),
       ]);

  /// The rule of a NIP-46 permission, such as `sign_event:1` or `ping`.
  factory Rule.fromPermission(
    String permission, {
    RuleAction action = RuleAction.allow,
  }) {
    final colon = permission.indexOf(':');
    final kind = colon == -1
        ? null
        : int.tryParse(permission.substring(colon + 1));
    // A kind it cannot read must not widen the permission to every kind.
    if (kind == null) return Rule(action: action, method: permission);
    return Rule(
      action: action,
      method: permission.substring(0, colon),
      kind: kind,
    );
  }

  /// The narrowest rule for [request]: every condition it can have, set to the
  /// values of the request.
  factory Rule.forRequest(
    Nip46Request request, {
    RuleAction action = RuleAction.allow,
  }) {
    final method = request.command.method;
    switch (request.command) {
      case Nip46Commands.signEvent:
        final Map event;
        try {
          event = jsonDecode(request.params.first) as Map;
        } catch (_) {
          // only an imported request can hold an event the bunker cannot read
          return Rule(action: action, method: method);
        }
        return Rule(
          action: action,
          method: method,
          kind: event['kind'] as int?,
          tags: [
            for (final tag in event['tags'] as List? ?? const [])
              if ((tag as List).isNotEmpty) [for (final value in tag) '$value'],
          ],
          content: event['content'] as String? ?? '',
        );
      case Nip46Commands.nip04Encrypt ||
          Nip46Commands.nip04Decrypt ||
          Nip46Commands.nip44Encrypt ||
          Nip46Commands.nip44Decrypt:
        return Rule(
          action: action,
          method: method,
          pubkey: request.params.firstOrNull,
        );
      default:
        return Rule(action: action, method: method);
    }
  }

  factory Rule.fromJson(Map<String, dynamic> json) => Rule(
    action: RuleAction.values.byName(json['action']),
    method: json['method'],
    kind: json['kind'],
    tags: [
      for (final tag in json['tags'] as List? ?? const [])
        List<String>.from(tag),
    ],
    content: json['content'],
    pubkey: json['pubkey'],
  );

  Map<String, dynamic> toJson() => {
    'action': action.name,
    'method': method,
    'kind': ?kind,
    if (tags.isNotEmpty) 'tags': tags,
    'content': ?content,
    'pubkey': ?pubkey,
  };

  Rule copyWith({RuleAction? action}) => Rule(
    action: action ?? this.action,
    method: method,
    kind: kind,
    tags: tags,
    content: content,
    pubkey: pubkey,
  );

  bool matches(Nip46Request request) => covers(Rule.forRequest(request));

  /// Whether this rule matches every request that [other] matches, that is
  /// whether [other] has all its conditions.
  bool covers(Rule other) =>
      method == other.method &&
      (kind == null || kind == other.kind) &&
      (content == null || content == other.content) &&
      (pubkey == null || pubkey == other.pubkey) &&
      tags.every((tag) => other.tags.any((other) => _sameTag(tag, other)));

  bool hasSameConditions(Rule other) => covers(other) && other.covers(this);

  static bool _sameTag(List<String> a, List<String> b) =>
      a.length == b.length &&
      Iterable.generate(a.length).every((i) => a[i] == b[i]);

  @override
  bool operator ==(Object other) =>
      other is Rule &&
      other.action == action &&
      other.method == method &&
      other.kind == kind &&
      other.content == content &&
      other.pubkey == pubkey &&
      other.tags.length == tags.length &&
      Iterable.generate(tags.length)
          .every((i) => _sameTag(tags[i], other.tags[i]));

  @override
  int get hashCode => Object.hash(
    action,
    method,
    kind,
    content,
    pubkey,
    Object.hashAll([for (final tag in tags) Object.hashAll(tag)]),
  );

  @override
  String toString() => 'Rule(${toJson()})';
}
