import 'package:dostr_fetchers/dostr_fetchers.dart';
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
  /// if it was pending, and once signed the version it replaced. Otherwise
  /// it came to the app of [appId], see [BunkerRequest.appId]. [userPubkey]
  /// is the account that signed, see [BunkerRequest.signedId].
  Future<void> putAnswer(
    AnsweredRequest answered,
    BunkerRequestStatus status, {
    String? appId,
    String? userPubkey,
  }) async {
    final (:request, :decision) = answered;
    final isSigned = status == BunkerRequestStatus.processed;
    await _storage.updateRequest(request.key, (stored) {
      // an answered one is another request, whose id the app used again
      final pending = stored?.status == BunkerRequestStatus.pending
          ? stored
          : null;
      return BunkerRequest(
        originalRequest: request,
        appId: pending?.appId ?? appId,
        date: pending?.date,
        status: status,
        decision: decision,
        answeredAt: DateTime.now(),
        replaced: isSigned ? pending?.replaced : null,
        signedId: isSigned && userPubkey != null
            ? eventIdOf(request, pubkey: userPubkey)
            : null,
      );
    });
    update();
  }

  /// Keeps with the request of [key] [replaced], a version older than its
  /// event, see [BunkerRequest.replaced]. While the request waits, it takes
  /// the place of the version kept before when [overwrite]. Once signed, the
  /// request keeps the first one. Once refused, none.
  Future<void> keepReplaced(
    String key,
    EventLookup replaced, {
    bool overwrite = false,
  }) async {
    await _storage.updateRequest(key, (request) {
      final keeps = switch (request?.status) {
        BunkerRequestStatus.pending => overwrite || request!.replaced == null,
        BunkerRequestStatus.processed => request!.replaced == null,
        BunkerRequestStatus.blocked || null => false,
      };
      return keeps ? (request!..replaced = replaced) : null;
    });
    update();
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
