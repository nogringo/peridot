import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/storage/app_storage.dart';

/// The requests of the apps. They stay in the storage: listeners hear of
/// every change and query again what they show.
class RequestLog extends Controller {
  final AppStorage _storage;

  RequestLog(this._storage);

  Future<BunkerRequest?> get(String key) => _storage.getRequest(key);

  /// The requests matching [query], the newest first.
  Future<List<BunkerRequest>> find(
    RequestQuery query, {
    int offset = 0,
    int? limit,
  }) => _storage.findRequests(query, offset: offset, limit: limit);

  Future<int> count(RequestQuery query) => _storage.countRequests(query);

  /// Adds [request], or replaces the one with its key.
  Future<void> put(BunkerRequest request) async {
    await _storage.putRequest(request);
    update();
  }

  /// Saves the answer to a request, which keeps the date it came and its app
  /// if it was pending. Otherwise it came to the app of [appId], see
  /// [BunkerRequest.appId].
  Future<void> putAnswer(
    AnsweredRequest answered,
    BunkerRequestStatus status, {
    String? appId,
  }) async {
    final (:request, :decision) = answered;
    final pending = await get(request.key);
    await put(
      BunkerRequest(
        originalRequest: request,
        appId: pending?.appId ?? appId,
        date: pending?.date,
        status: status,
        decision: decision,
        answeredAt: DateTime.now(),
      ),
    );
  }

  Future<void> delete(Iterable<String> keys) async {
    await _storage.deleteRequests(keys);
    update();
  }

  Future<void> deleteWhere(RequestQuery query) async {
    await _storage.deleteRequestsWhere(query);
    update();
  }
}
