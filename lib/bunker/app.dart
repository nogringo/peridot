import 'package:peridot/bunker/common_commands.dart';
import 'package:peridot/bunker/decision.dart';
import 'package:peridot/bunker/nip46_request.dart';
import 'package:peridot/bunker/rule.dart';

/// What happens to a request that no rule of the app decides:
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

  /// See [decide]. The bunker keeps one rule for each set of conditions.
  final List<Rule> rules;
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
    List<Rule> rules = const [],
    this.authorisationMode = AuthorisationMode.alwaysAsk,
    this.isEnabled = false,
    this.removeClientTag = false,
    this.listenOnUserPubkey = false,
  }) : relays = List.unmodifiable(relays),
       previousRelays = List.unmodifiable(previousRelays),
       rules = List.unmodifiable(rules);

  /// [appPubkey] and [bunkerPubkey] stay, since the bunker tells its apps apart
  /// by them. [userPubkey] moves the app to another account. The bunker sets
  /// [previousRelays] itself.
  App copyWith({
    String? userPubkey,
    String? name,
    List<String>? relays,
    List<Rule>? rules,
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
    rules: rules ?? this.rules,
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
      rules: switch (json) {
        {'rules': final List rules} => [
          for (final rule in rules) Rule.fromJson(rule),
        ],
        // saved before permissions became rules
        {'permissions': final List permissions} => [
          for (final permission in permissions)
            Rule.fromPermission(
              permission['command'],
              action: permission['isAllowed'] == false
                  ? RuleAction.reject
                  : RuleAction.allow,
            ),
        ],
        _ => const [],
      },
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
      'rules': [for (final rule in rules) rule.toJson()],
      'authorisationMode': authorisationMode.name,
      'isEnabled': isEnabled,
      'removeClientTag': removeClientTag,
      'listenOnUserPubkey': listenOnUserPubkey,
    };
  }

  /// The answer the settings of the app give to [request], null when they
  /// leave it to the user. The rules come before the trust level, see
  /// [decidingRule].
  ({bool isAllowed, RequestDecision decision})? decide(Nip46Request request) {
    if (!isEnabled) {
      return (isAllowed: false, decision: RequestDecision.appDisabled);
    }

    if (decidingRule(request) case final rule?) {
      return switch (rule.action) {
        RuleAction.allow => (
          isAllowed: true,
          decision: RequestDecision.rule(rule),
        ),
        RuleAction.reject => (
          isAllowed: false,
          decision: RequestDecision.rule(rule),
        ),
        RuleAction.ask => null,
      };
    }

    final trusted = switch (authorisationMode) {
      AuthorisationMode.fullyTrust => true,
      AuthorisationMode.allowCommonRequests => commonCommands.contains(
        request.commandString,
      ),
      AuthorisationMode.alwaysAsk => false,
    };
    if (!trusted) return null;
    return (
      isAllowed: true,
      decision: RequestDecision.authorisationMode(authorisationMode),
    );
  }

  /// The rule that decides [request], null when none matches it. Among the
  /// rules that match, the narrowest decide: `sign_event` kind 1 over
  /// `sign_event`. When they disagree, refusing wins over asking, which wins
  /// over allowing.
  Rule? decidingRule(Nip46Request request) {
    final target = Rule.forRequest(request);
    final matching = [
      for (final rule in rules)
        if (rule.covers(target)) rule,
    ];
    final narrowest = [
      for (final rule in matching)
        if (!matching.any((other) => rule.covers(other) && !other.covers(rule)))
          rule,
    ];
    for (final action in [
      RuleAction.reject,
      RuleAction.ask,
      RuleAction.allow,
    ]) {
      final rule = narrowest.where((rule) => rule.action == action).firstOrNull;
      if (rule != null) return rule;
    }
    return null;
  }
}
