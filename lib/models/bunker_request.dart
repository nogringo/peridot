import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/utils/describe_rule.dart' show isHexKey;

enum BunkerRequestStatus {
  pending,
  blocked,
  processed,

  /// Allowed, but the bunker could not run it, see [BunkerRequest.error].
  failed;

  /// Whether the user can still allow the request: even a blocked one.
  bool get canBeAllowed => this == pending || this == blocked;
}

extension RequestKey on AppRequest {
  /// Tells the requests apart in the log, which [AppRequest.id] alone does
  /// not.
  String get key => sha256
      .convert(
        utf8.encode(
          jsonEncode(switch (origin) {
            Nip46Origin(:final appPubkey, :final bunkerPubkey) => [
              appPubkey,
              bunkerPubkey,
              id,
            ],
            Nip55Origin() => [appId, id],
          }),
        ),
      )
      .toString();
}

extension RequestOtherParty on AppRequest {
  /// The other party of an encryption or a decryption, see [Rule.pubkey].
  String? get otherParty => switch (this) {
    AppRequest(
      command: Nip46Commands.nip04Encrypt ||
          Nip46Commands.nip04Decrypt ||
          Nip46Commands.nip44Encrypt ||
          Nip46Commands.nip44Decrypt,
      params: [final pubkey, _, ...],
    )
        when isHexKey(pubkey) =>
      pubkey,
    _ => null,
  };
}

class BunkerRequest {
  /// How long a NIP-46 app is taken to wait for the answer to a request, see
  /// [expiresAt]. NIP-46 sets no limit.
  static const nip46Lifetime = Duration(minutes: 5);

  AppRequest originalRequest;

  String get key => originalRequest.key;

  /// See [AppRequest.appId].
  String get appId => originalRequest.appId;

  /// When the request came.
  DateTime date;
  BunkerRequestStatus status;

  /// Null while pending, and for a request answered before it was kept.
  RequestDecision? decision;
  DateTime? answeredAt;

  /// The version of the account that the replaceable event to sign replaces,
  /// as the relays gave it when the request came, or when its page last
  /// opened while it waited: an [EventFound], or an [EventNotFound] when the
  /// account had none. A refused request keeps none.
  EventLookup? replaced;

  /// The id of the event it signed, see [eventIdOf]. Null also for a request
  /// answered before it was kept.
  String? signedId;

  /// Why it failed, as the app was told.
  String? error;

  BunkerRequest({
    required this.originalRequest,
    DateTime? date,
    this.status = BunkerRequestStatus.pending,
    this.decision,
    this.answeredAt,
    this.replaced,
    this.signedId,
    this.error,
  }) : date = date ?? DateTime.now();

  /// When the app of a pending request has probably stopped waiting for the
  /// answer. Null for a NIP-55 app, which cancels a request it gave up.
  DateTime? get expiresAt =>
      status == BunkerRequestStatus.pending &&
          originalRequest.origin is Nip46Origin
      ? date.add(nip46Lifetime)
      : null;

  bool isExpiredAt(DateTime time) => switch (expiresAt) {
    final expiresAt? => !time.isBefore(expiresAt),
    null => false,
  };

  /// [apps] find the app of a request saved before the log kept it.
  factory BunkerRequest.fromJson(
    Map<String, dynamic> json, {
    Iterable<App> apps = const [],
  }) {
    final original = json['originalRequest'] as Map<String, dynamic>;
    return BunkerRequest(
      originalRequest: AppRequest.fromJson(
        original,
        appId:
            json['appId'] ??
            appOf(apps, original['appPubkey'], original['bunkerPubkey'])?.id,
      ),
      date: DateTime.parse(json['date']),
      status: BunkerRequestStatus.values.byName(json['status']),
      decision: switch (json['decision']) {
        final Map<String, dynamic> decision => RequestDecision.fromJson(
          decision,
        ),
        _ => null,
      },
      answeredAt: switch (json['answeredAt']) {
        final String date => DateTime.parse(date),
        _ => null,
      },
      replaced: switch (json['replaced']) {
        {'event': null} => const EventNotFound(),
        {'event': final event} => switch (Nip01Event.tryFromJson(event)) {
          final event? => EventFound(event),
          null => null,
        },
        _ => null,
      },
      signedId: json['signedId'],
      error: json['error'],
    );
  }

  /// Leaves out the text of an encryption that nobody can allow anymore.
  Map<String, dynamic> toJson() {
    final kept = status.canBeAllowed
        ? originalRequest
        : originalRequest.withoutText();
    return {
      'originalRequest': kept.toJson(),
      'appId': appId,
      'date': date.toIso8601String(),
      'status': status.name,
      'decision': ?decision?.toJson(),
      'answeredAt': ?answeredAt?.toIso8601String(),
      'replaced': ?switch (replaced) {
        EventFound(:final event) => {'event': event.toJson()},
        EventNotFound() => {'event': null},
        _ => null,
      },
      'signedId': ?signedId,
      'error': ?error,
    };
  }
}
