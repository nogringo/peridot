import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:peridot/bunker/bunker.dart';

enum BunkerRequestStatus { pending, blocked, processed }

extension RequestKey on Nip46Request {
  /// Tells the requests apart in the log. Each app picks its own ids, so two
  /// apps can send the same [Nip46Request.id].
  String get key => sha256
      .convert(utf8.encode(jsonEncode([appPubkey, bunkerPubkey, id])))
      .toString();
}

class BunkerRequest {
  Nip46Request originalRequest;

  String get key => originalRequest.key;

  /// The [App.id] of the app it came to, which may since be deleted.
  String appId;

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

  /// Without [appId], the request came to the app with the key it was sent
  /// to.
  BunkerRequest({
    required this.originalRequest,
    String? appId,
    DateTime? date,
    this.status = BunkerRequestStatus.pending,
    this.decision,
    this.answeredAt,
    this.replaced,
    this.signedId,
  }) : appId =
           appId ??
           Nip46Connection.idOf(
             originalRequest.appPubkey,
             originalRequest.bunkerPubkey,
           ),
       date = date ?? DateTime.now();

  /// [apps] find the app of a request saved before the log kept it.
  factory BunkerRequest.fromJson(
    Map<String, dynamic> json, {
    Iterable<App> apps = const [],
  }) {
    final originalRequest = Nip46Request.fromJson(json['originalRequest']);
    return BunkerRequest(
      originalRequest: originalRequest,
      appId:
          json['appId'] ??
          appOf(
            apps,
            originalRequest.appPubkey,
            originalRequest.bunkerPubkey,
          )?.id,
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
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'originalRequest': originalRequest.toJson(),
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
    };
  }
}
