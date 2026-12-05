import 'package:peridot/bunker/app.dart';
import 'package:peridot/bunker/nip46_request.dart';

enum DecisionReason {
  user,

  /// A permission of the app, see [RequestDecision.permission].
  permission,

  /// The trust level of the app, see [RequestDecision.authorisationMode].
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

  final AuthorisationMode? authorisationMode;

  const RequestDecision._(
    this.reason, {
    this.permission,
    this.authorisationMode,
  });

  static const user = RequestDecision._(DecisionReason.user);
  static const noPermissionNeeded = RequestDecision._(
    DecisionReason.noPermissionNeeded,
  );
  static const appDisabled = RequestDecision._(DecisionReason.appDisabled);

  const RequestDecision.permission(String command)
    : this._(DecisionReason.permission, permission: command);

  const RequestDecision.authorisationMode(AuthorisationMode mode)
    : this._(DecisionReason.authorisationMode, authorisationMode: mode);

  factory RequestDecision.fromJson(Map<String, dynamic> json) {
    return RequestDecision._(
      DecisionReason.values.byName(json['reason']),
      permission: json['permission'],
      authorisationMode: switch (json['authorisationMode']) {
        final String mode => AuthorisationMode.fromJson(mode),
        _ => null,
      },
    );
  }

  Map<String, dynamic> toJson() => {
    'reason': reason.name,
    'permission': ?permission,
    'authorisationMode': ?authorisationMode?.name,
  };

  @override
  bool operator ==(Object other) =>
      other is RequestDecision &&
      other.reason == reason &&
      other.permission == permission &&
      other.authorisationMode == authorisationMode;

  @override
  int get hashCode => Object.hash(reason, permission, authorisationMode);

  @override
  String toString() => 'RequestDecision(${toJson()})';
}

/// A request the bunker answered, and who decided the answer.
typedef AnsweredRequest = ({Nip46Request request, RequestDecision decision});
