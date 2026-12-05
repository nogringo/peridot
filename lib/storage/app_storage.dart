import 'package:peridot/models/bunker_request.dart';

/// Everything an [AppStorage] keeps, to fill a new one.
typedef AppData = ({
  Map<String, Object?> settings,
  List<Map<String, dynamic>> requests,
});

/// Where Peridot keeps its data. The settings are few and read whole at
/// startup. The requests stay on disk and are queried as screens need them.
abstract interface class AppStorage {
  Future<Map<String, Object?>> readSettings();

  Future<void> writeSettings(Map<String, Object?> values);

  /// The request of [BunkerRequest.key].
  Future<BunkerRequest?> getRequest(String key);

  /// Adds [request], or replaces the one with its key.
  Future<void> putRequest(BunkerRequest request);

  /// The requests matching [query], the newest first.
  Future<List<BunkerRequest>> findRequests(
    RequestQuery query, {
    int offset = 0,
    int? limit,
  });

  Future<int> countRequests(RequestQuery query);

  Future<void> deleteRequests(Iterable<String> keys);

  Future<void> deleteRequestsWhere(RequestQuery query);

  Future<void> close();
}

/// Matches every request when empty.
class RequestQuery {
  final String? appPubkey;
  final BunkerRequestStatus? status;

  /// Such as `sign_event:1`, see [Nip46Request.commandString].
  final String? command;

  const RequestQuery({this.appPubkey, this.status, this.command});
}

/// The requests of [data] this version can read: an older one may have saved
/// some in another shape.
Iterable<BunkerRequest> readableRequests(AppData data) sync* {
  for (final json in data.requests) {
    final BunkerRequest request;
    try {
      request = BunkerRequest.fromJson(json);
    } catch (_) {
      continue;
    }
    yield request;
  }
}

/// [Nip46Request.commandString], or the bare method when the event to sign
/// cannot be read, which only an imported request can hold.
String commandOf(BunkerRequest request) {
  final original = request.originalRequest;
  try {
    return original.commandString;
  } catch (_) {
    return original.command.method;
  }
}
