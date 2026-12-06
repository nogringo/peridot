import 'package:peridot/bunker/app.dart';
import 'package:peridot/bunker/app_request.dart';
import 'package:peridot/bunker/rule.dart';

enum DecisionReason {
  user,

  /// A rule of the app, see [RequestDecision.rule].
  rule,

  /// A permission of the app, before permissions became rules. Only the
  /// requests answered by then have it, see [RequestDecision.permission].
  permission,

  /// The trust level of the app, before rules replaced it. Only the requests
  /// answered by then have it, see [RequestDecision.authorisationMode].
  authorisationMode,

  /// The request only touches the session of the app, such as `logout`.
  noPermissionNeeded,

  appDisabled,
}

/// Who allowed or refused a request: the user, or a setting of the app.
class RequestDecision {
  final DecisionReason reason;

  /// The command of the deciding permission, such as `sign_event` for a
  /// `sign_event:1` that has no permission of its own.
  final String? permission;

  /// The deciding rule, as it was then.
  final Rule? rule;

  final AuthorisationMode? authorisationMode;

  const RequestDecision._(
    this.reason, {
    this.permission,
    this.rule,
    this.authorisationMode,
  });

  static const user = RequestDecision._(DecisionReason.user);
  static const noPermissionNeeded = RequestDecision._(
    DecisionReason.noPermissionNeeded,
  );
  static const appDisabled = RequestDecision._(DecisionReason.appDisabled);

  const RequestDecision.rule(Rule rule)
    : this._(DecisionReason.rule, rule: rule);

  const RequestDecision.permission(String command)
    : this._(DecisionReason.permission, permission: command);

  const RequestDecision.authorisationMode(AuthorisationMode mode)
    : this._(DecisionReason.authorisationMode, authorisationMode: mode);

  factory RequestDecision.fromJson(Map<String, dynamic> json) {
    return RequestDecision._(
      DecisionReason.values.byName(json['reason']),
      permission: json['permission'],
      rule: switch (json['rule']) {
        final Map<String, dynamic> rule => Rule.fromJson(rule),
        _ => null,
      },
      authorisationMode: switch (json['authorisationMode']) {
        final String mode => AuthorisationMode.fromJson(mode),
        _ => null,
      },
    );
  }

  Map<String, dynamic> toJson() => {
    'reason': reason.name,
    'permission': ?permission,
    'rule': ?rule?.toJson(),
    'authorisationMode': ?authorisationMode?.name,
  };

  @override
  bool operator ==(Object other) =>
      other is RequestDecision &&
      other.reason == reason &&
      other.permission == permission &&
      other.rule == rule &&
      other.authorisationMode == authorisationMode;

  @override
  int get hashCode => Object.hash(reason, permission, rule, authorisationMode);

  @override
  String toString() => 'RequestDecision(${toJson()})';
}

/// A request the bunker answered, and who decided the answer.
typedef AnsweredRequest = ({AppRequest request, RequestDecision decision});

/// A request that [decision] allowed but the bunker could not run, and the
/// [error] its app got.
typedef FailedRequest = ({
  AppRequest request,
  RequestDecision decision,
  String error,
});
