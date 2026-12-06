import 'package:peridot/bunker/decision.dart';
import 'package:peridot/bunker/nip46_request.dart';
import 'package:peridot/bunker/rule.dart';

/// The rules that allow every request of an app, see [Bunker.allowEverything].
final allowEverythingRules = [
  for (final command in Nip46Commands.values)
    // they need no permission
    if (command != Nip46Commands.switchRelays &&
        command != Nip46Commands.logout)
      Rule(method: command.method),
];

/// The trust level of an app, before rules replaced it: what happened to a
/// request that no rule decided. Only the apps and the requests saved by then
/// have it.
enum AuthorisationMode {
  alwaysAsk,
  allowCommonRequests,
  fullyTrust;

  /// Also reads the values saved by 1.x, such as `AuthorisationMode.allwaysAsk`.
  static AuthorisationMode fromJson(String value) {
    final name = value.split('.').last;
    return name == 'allwaysAsk' ? alwaysAsk : values.byName(name);
  }

  /// The rules that do what this level did.
  List<Rule> get rules => switch (this) {
    alwaysAsk => const [],
    allowCommonRequests => [
      Rule(method: Nip46Commands.connect.method),
      Rule(method: Nip46Commands.getPublicKey.method),
    ],
    fullyTrust => allowEverythingRules,
  };
}

/// The app of [apps] that a request from [appPubkey] to [bunkerPubkey] is for.
App? appOf(Iterable<App> apps, String appPubkey, String bunkerPubkey) => apps
    .where(
      (app) =>
          app.appPubkey == appPubkey &&
          (app.bunkerPubkey == bunkerPubkey ||
              (app.listenOnUserPubkey && app.userPubkey == bunkerPubkey)),
    )
    .firstOrNull;

/// A connected app. It cannot change: give a [copyWith] to the `updateApp` of
/// the bunker.
class App {
  final String appPubkey;
  final String bunkerPubkey;

  /// Tells apps apart, which [appPubkey] alone does not: a client can connect
  /// twice with the same key.
  String get id => idOf(appPubkey, bunkerPubkey);

  static String idOf(String appPubkey, String bunkerPubkey) =>
      '$appPubkey-$bunkerPubkey';

  final String userPubkey;
  final String? name;

  /// The canonical url of the app, as the app gave it: only for display.
  final String? url;

  /// A small picture of the app, as the app gave it: only for display.
  final String? image;

  final List<String> relays;

  /// The relays the app used before [relays] changed. The bunker keeps
  /// listening and answering there until the app sends `switch_relays`.
  final List<String> previousRelays;

  /// See [decide]. The bunker keeps one rule for each set of conditions.
  final List<Rule> rules;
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
    this.url,
    this.image,
    required List<String> relays,
    List<String> previousRelays = const [],
    List<Rule> rules = const [],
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
    bool? isEnabled,
    bool? removeClientTag,
    bool? listenOnUserPubkey,
  }) => App(
    appPubkey: appPubkey,
    bunkerPubkey: bunkerPubkey,
    userPubkey: userPubkey ?? this.userPubkey,
    name: name ?? this.name,
    url: url,
    image: image,
    relays: relays ?? this.relays,
    previousRelays: previousRelays,
    rules: rules ?? this.rules,
    isEnabled: isEnabled ?? this.isEnabled,
    removeClientTag: removeClientTag ?? this.removeClientTag,
    listenOnUserPubkey: listenOnUserPubkey ?? this.listenOnUserPubkey,
  );

  factory App.fromJson(Map<String, dynamic> json) {
    final app = App(
      appPubkey: json['appPubkey'],
      bunkerPubkey: json['bunkerPubkey'],
      userPubkey: json['userPubkey'],
      name: json['name'],
      url: json['url'],
      image: json['image'],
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
      isEnabled: json['isEnabled'] as bool? ?? false,
      removeClientTag: json['removeClientTag'] as bool? ?? false,
      listenOnUserPubkey: json['listenOnUserPubkey'] as bool? ?? false,
    );
    return switch (json['authorisationMode']) {
      final String mode => app.withMissingRules(
        AuthorisationMode.fromJson(mode).rules,
      ),
      _ => app,
    };
  }

  Map<String, dynamic> toJson() {
    return {
      'appPubkey': appPubkey,
      'bunkerPubkey': bunkerPubkey,
      'userPubkey': userPubkey,
      'name': name,
      'url': url,
      'image': image,
      'relays': relays,
      'previousRelays': previousRelays,
      'rules': [for (final rule in rules) rule.toJson()],
      'isEnabled': isEnabled,
      'removeClientTag': removeClientTag,
      'listenOnUserPubkey': listenOnUserPubkey,
    };
  }

  /// The answer the settings of the app give to [request] at [time], now by
  /// default, null when they leave it to the user, such as when no rule
  /// matches it. See [decidingRule]. The quotas of the rules are left to the
  /// bunker, see `Bunker.decide`.
  ({bool isAllowed, RequestDecision decision})? decide(
    Nip46Request request, {
    DateTime? time,
  }) {
    if (!isEnabled) {
      return (isAllowed: false, decision: RequestDecision.appDisabled);
    }

    if (decidingRule(request, time: time) case final rule?) {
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
    return null;
  }

  /// Those of [rules] that this app has no rule with the same conditions for.
  List<Rule> missingRules(Iterable<Rule> rules) => [
    for (final rule in rules)
      if (!this.rules.any(rule.hasSameConditions)) rule,
  ];

  /// This app with its rules and the [missingRules] of [rules].
  App withMissingRules(Iterable<Rule> rules) =>
      copyWith(rules: [...this.rules, ...missingRules(rules)]);

  /// The rules of this app once [rule] takes the place of the rule with its
  /// conditions or of [replacing], see `Bunker.setRule`.
  List<Rule> rulesWith(Rule rule, {Rule? replacing}) {
    final edited = replacing == null
        ? null
        : rules.where(replacing.hasSameConditions).firstOrNull;
    bool replaced(Rule existing) =>
        existing.hasSameConditions(rule) ||
        (replacing != null && existing.hasSameConditions(replacing));
    final index = rules.indexWhere(replaced);
    final result = [...rules.where((e) => !replaced(e))];
    final position = index == -1 ? result.length : index;
    result.insert(
      position,
      rule.withReplaced(_replacedBy(rule, replacing: replacing)),
    );
    // a rule that leaves the conditions of the rule it replaced ends early
    if (edited?.replaced case final restored?
        when !restored.hasSameConditions(rule)) {
      result.insert(position + 1, restored);
    }
    return result;
  }

  /// The rule that [rule] takes the place of until it expires: the rule with
  /// its conditions, or the one that rule itself replaced. An edited rule
  /// keeps the one it replaced, rather than its own previous version.
  Rule? _replacedBy(Rule rule, {Rule? replacing}) {
    if (rule.expiresAt == null) return null;
    final previous = rules.where(rule.hasSameConditions).firstOrNull;
    if (previous == null) return null;
    final isEdited = replacing != null && previous.hasSameConditions(replacing);
    return isEdited || previous.expiresAt != null
        ? previous.replaced
        : previous;
  }

  /// The rules that decide at [time]: an expired rule gives way to the rule
  /// it replaced, see [Rule.replaced].
  List<Rule> rulesAt(DateTime time) => [
    for (final rule in rules)
      if (!rule.isExpiredAt(time)) rule else ?rule.replaced,
  ];

  /// The rule that decides [request] at [time], now by default, null when
  /// none matches it. Among the rules that match, the narrowest decide:
  /// `sign_event` kind 1 over `sign_event`. When they disagree, refusing wins
  /// over asking, which wins over allowing.
  Rule? decidingRule(Nip46Request request, {DateTime? time}) =>
      decidingRuleFor(Rule.forRequest(request), time: time);

  /// The rule that decides the requests that have all the conditions of
  /// [target], as [decidingRule] does. A narrower rule may decide some of them.
  Rule? decidingRuleFor(Rule target, {DateTime? time}) {
    final matching = [
      for (final rule in rulesAt(time ?? DateTime.now()))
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
