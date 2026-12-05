import 'dart:convert';

import 'package:crypto/crypto.dart';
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

  /// Without [appId], the request came to the app with the key it was sent
  /// to.
  BunkerRequest({
    required this.originalRequest,
    String? appId,
    DateTime? date,
    this.status = BunkerRequestStatus.pending,
    this.decision,
    this.answeredAt,
  }) : appId =
           appId ??
           App.idOf(originalRequest.appPubkey, originalRequest.bunkerPubkey),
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
    };
  }
}
