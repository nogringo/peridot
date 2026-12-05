import 'package:peridot/bunker/bunker.dart';

enum BunkerRequestStatus { pending, blocked, processed }

class BunkerRequest {
  Nip46Request originalRequest;

  /// When the request came.
  DateTime date;
  BunkerRequestStatus status;

  /// Null while pending, and for a request answered before it was kept.
  RequestDecision? decision;
  DateTime? answeredAt;

  BunkerRequest({
    required this.originalRequest,
    DateTime? date,
    this.status = BunkerRequestStatus.pending,
    this.decision,
    this.answeredAt,
  }) : date = date ?? DateTime.now();

  factory BunkerRequest.fromJson(Map<String, dynamic> json) {
    return BunkerRequest(
      originalRequest: Nip46Request.fromJson(json['originalRequest']),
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
      'date': date.toIso8601String(),
      'status': status.name,
      'decision': ?decision?.toJson(),
      'answeredAt': ?answeredAt?.toIso8601String(),
    };
  }
}
