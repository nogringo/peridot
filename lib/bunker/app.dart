import 'package:peridot/bunker/common_commands.dart';
import 'package:peridot/bunker/decision.dart';
import 'package:peridot/bunker/permission.dart';

/// What happens to a request that no permission of the app allows or refuses:
/// [alwaysAsk] queues it, [allowCommonRequests] runs it when it is one of the
/// common requests and queues it otherwise, [fullyTrust] runs it.
enum AuthorisationMode {
  alwaysAsk,
  allowCommonRequests,
  fullyTrust;

  /// Also reads the values saved by 1.x, such as `AuthorisationMode.allwaysAsk`.
  static AuthorisationMode fromJson(String value) {
    final name = value.split('.').last;
    return name == 'allwaysAsk' ? alwaysAsk : values.byName(name);
  }
}

/// A connected app. It cannot change: give a [copyWith] to the `updateApp` of
/// the bunker.
class App {
  final String appPubkey;
  final String bunkerPubkey;
  final String userPubkey;
  final String? name;
  final List<String> relays;

  /// The relays the app used before [relays] changed. The bunker keeps
  /// listening and answering there until the app sends `switch_relays`.
  final List<String> previousRelays;

  final List<Permission> permissions;
  final AuthorisationMode authorisationMode;
  final bool isEnabled;
  final bool removeClientTag;

  /// Also takes the requests sent to [userPubkey] instead of [bunkerPubkey],
  /// for the clients that address the wrong key. The relays of the app then
  /// see the user pubkey in the bunker REQ.
  final bool listenOnUserPubkey;

  App({
    required this.appPubkey,
    required this.bunkerPubkey,
    required this.userPubkey,
    this.name,
    required List<String> relays,
    List<String> previousRelays = const [],
    List<Permission> permissions = const [],
    this.authorisationMode = AuthorisationMode.alwaysAsk,
    this.isEnabled = false,
    this.removeClientTag = false,
    this.listenOnUserPubkey = false,
  }) : relays = List.unmodifiable(relays),
       previousRelays = List.unmodifiable(previousRelays),
       permissions = List.unmodifiable(permissions);

  /// [appPubkey] and [bunkerPubkey] stay, since the bunker tells its apps apart
  /// by them. [userPubkey] moves the app to another account. The bunker sets
  /// [previousRelays] itself.
  App copyWith({
    String? userPubkey,
    String? name,
    List<String>? relays,
    List<Permission>? permissions,
    AuthorisationMode? authorisationMode,
    bool? isEnabled,
    bool? removeClientTag,
    bool? listenOnUserPubkey,
  }) => App(
    appPubkey: appPubkey,
    bunkerPubkey: bunkerPubkey,
    userPubkey: userPubkey ?? this.userPubkey,
    name: name ?? this.name,
    relays: relays ?? this.relays,
    previousRelays: previousRelays,
    permissions: permissions ?? this.permissions,
    authorisationMode: authorisationMode ?? this.authorisationMode,
    isEnabled: isEnabled ?? this.isEnabled,
    removeClientTag: removeClientTag ?? this.removeClientTag,
    listenOnUserPubkey: listenOnUserPubkey ?? this.listenOnUserPubkey,
  );

  factory App.fromJson(Map<String, dynamic> json) {
    return App(
      appPubkey: json['appPubkey'],
      bunkerPubkey: json['bunkerPubkey'],
      userPubkey: json['userPubkey'],
      name: json['name'],
      relays: List<String>.from(json['relays']),
      previousRelays: List<String>.from(json['previousRelays'] ?? const []),
      permissions: (json['permissions'] as List)
          .map((permission) => Permission.fromJson(permission))
          .toList(),
      authorisationMode: AuthorisationMode.fromJson(json['authorisationMode']),
      isEnabled: json['isEnabled'] as bool? ?? false,
      removeClientTag: json['removeClientTag'] as bool? ?? false,
      listenOnUserPubkey: json['listenOnUserPubkey'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'appPubkey': appPubkey,
      'bunkerPubkey': bunkerPubkey,
      'userPubkey': userPubkey,
      'name': name,
      'relays': relays,
      'previousRelays': previousRelays,
      'permissions': permissions
          .map((permission) => permission.toJson())
          .toList(),
      'authorisationMode': authorisationMode.name,
      'isEnabled': isEnabled,
      'removeClientTag': removeClientTag,
      'listenOnUserPubkey': listenOnUserPubkey,
    };
  }

  List<Permission> getMatchingPermissions(String command) {
    return permissions
        .where((permission) => permission.command == command)
        .toList();
  }

  /// The permissions of [command], or else those of its method: `sign_event`
  /// applies to `sign_event:1` unless a `sign_event:1` permission exists.
  List<Permission> _decidingPermissions(String command) {
    final exact = getMatchingPermissions(command);
    if (exact.isNotEmpty) return exact;
    return getMatchingPermissions(command.split(':').first);
  }

  /// The answer the settings of the app give to [command], null when they
  /// leave it to the user. A permission comes before the trust level.
  ({bool isAllowed, RequestDecision decision})? decide(String command) {
    if (!isEnabled) {
      return (isAllowed: false, decision: RequestDecision.appDisabled);
    }

    final permissions = _decidingPermissions(command);
    if (permissions.isNotEmpty) {
      return (
        isAllowed: permissions.every((permission) => permission.isAllowed),
        decision: RequestDecision.permission(permissions.first.command),
      );
    }

    final trusted = switch (authorisationMode) {
      AuthorisationMode.fullyTrust => true,
      AuthorisationMode.allowCommonRequests => commonCommands.contains(command),
      AuthorisationMode.alwaysAsk => false,
    };
    if (!trusted) return null;
    return (
      isAllowed: true,
      decision: RequestDecision.authorisationMode(authorisationMode),
    );
  }
}
