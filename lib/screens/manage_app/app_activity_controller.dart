import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/storage/app_storage.dart';

/// The answered requests that the activity of an app shows.
enum ActivityFilter {
  all([
    BunkerRequestStatus.processed,
    BunkerRequestStatus.blocked,
    BunkerRequestStatus.failed,
  ]),
  allowed([BunkerRequestStatus.processed]),
  blocked([BunkerRequestStatus.blocked]);

  final List<BunkerRequestStatus> statuses;

  const ActivityFilter(this.statuses);
}

/// Every answered request of an app, read a page at a time.
class AppActivityController extends Controller {
  final Repository repository;

  /// See [App.id].
  final String appId;

  static const pageSize = 20;

  int _limit = pageSize;
  int _refreshes = 0;

  ActivityFilter filter = ActivityFilter.all;

  /// The newest requests of [filter], see [loadMore].
  List<BunkerRequest> requests = const [];
  int count = 0;

  /// Whether the app has answered requests, whatever [filter] shows.
  bool hasActivity = false;

  bool isLoaded = false;

  bool get hasMore => count > requests.length;

  AppActivityController(this.repository, this.appId) {
    repository.requestLog.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    repository.requestLog.removeListener(_refresh);
    super.dispose();
  }

  void filterBy(ActivityFilter filter) {
    this.filter = filter;
    _limit = pageSize;
    update();
    _refresh();
  }

  Future<void> loadMore() async {
    // A limit past the requests read means that page is on its way.
    if (!hasMore || _limit > requests.length) return;
    _limit += pageSize;
    await _refresh();
  }

  /// Deletes every request of [filter], shown or not.
  Future<void> deleteFiltered() async {
    for (final status in filter.statuses) {
      await repository.requestLog.deleteWhere(_query(status));
    }
  }

  void openRequest(BuildContext context, BunkerRequest request) {
    context.go(AppRoutes.appActivityRequest(appId, request.key));
  }

  RequestQuery _query(BunkerRequestStatus status) =>
      RequestQuery(appId: appId, status: status);

  Future<void> _refresh() async {
    final refresh = ++_refreshes;
    final log = repository.requestLog;
    final filter = this.filter;
    final limit = _limit;
    final counts = {
      for (final status in ActivityFilter.all.statuses)
        status: await log.count(_query(status)),
    };
    // The newest of each status, then the newest of them all.
    final requests = [
      for (final status in filter.statuses)
        ...await log.find(_query(status), limit: limit),
    ]..sort((a, b) => b.date.compareTo(a.date));
    if (refresh != _refreshes) return;

    this.requests = requests.take(limit).toList();
    count = filter.statuses.fold(0, (sum, status) => sum + counts[status]!);
    hasActivity = counts.values.any((count) => count > 0);
    isLoaded = true;
    update();
  }
}
