import 'dart:math';

import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/storage/app_storage.dart';

enum AppSortOption { name, lastUsed }

enum AppSortOrder { ascending, descending }

class AppWithRequests {
  App app;
  int pendingCount;
  int blockedCount;

  AppWithRequests({
    required this.app,
    required this.pendingCount,
    required this.blockedCount,
  });
}

class HomeController extends Controller {
  static void allowForever({required String command, required App app}) {
    Repository.bunker.allowForever(command: command, app: app);
  }

  static void rejectForever({required String command, required App app}) {
    Repository.bunker.rejectForever(command: command, app: app);
  }

  /// [pendingCounts] and [blockedCounts] go by app pubkey.
  static List<AppWithRequests> getSortedApps({
    Map<String, int> pendingCounts = const {},
    Map<String, int> blockedCounts = const {},
    AppSortOption sortOption = AppSortOption.name,
    AppSortOrder sortOrder = AppSortOrder.ascending,
    String? filterByAccount,
  }) {
    var apps = Repository.bunker.apps;

    if (filterByAccount != null) {
      apps = apps.where((app) => app.userPubkey == filterByAccount).toList();
    }

    List<AppWithRequests> result = [];

    for (var app in apps) {
      result.add(
        AppWithRequests(
          app: app,
          pendingCount: pendingCounts[app.appPubkey] ?? 0,
          blockedCount: blockedCounts[app.appPubkey] ?? 0,
        ),
      );
    }

    final isAscending = sortOrder == AppSortOrder.ascending;

    switch (sortOption) {
      case AppSortOption.name:
        result.sort((a, b) {
          final nameA = a.app.name?.toLowerCase() ?? '';
          final nameB = b.app.name?.toLowerCase() ?? '';
          return isAscending ? nameA.compareTo(nameB) : nameB.compareTo(nameA);
        });
        break;
      case AppSortOption.lastUsed:
        final lastUsedMap = Repository.to.appLastUsed;
        result.sort((a, b) {
          final lastUsedA = lastUsedMap[a.app.appPubkey] ?? 0;
          final lastUsedB = lastUsedMap[b.app.appPubkey] ?? 0;
          return isAscending
              ? lastUsedA.compareTo(lastUsedB)
              : lastUsedB.compareTo(lastUsedA);
        });
        break;
    }

    return result;
  }

  static const logsPageSize = 50;

  List<BunkerRequest> pendingRequests = [];
  Map<String, int> _pendingCounts = {};
  Map<String, int> _blockedCounts = {};
  List<AppWithRequests> appsWithRequests = [];

  /// The newest requests, read a page at a time, see [loadMoreLogs].
  List<BunkerRequest> logs = [];
  bool hasMoreLogs = false;
  // rows read so far, the requests of removed apps included
  int _logsRead = 0;
  bool _isLoadingLogs = false;
  int _refreshes = 0;

  AppSortOption sortOption = AppSortOption.name;
  AppSortOrder sortOrder = AppSortOrder.ascending;
  String? filterByAccount;

  void init() {
    Repository.to.addListener(_refresh);
    Repository.to.requestLog.addListener(_refresh);
    _refresh();
  }

  Future<void> _refresh() async {
    final refresh = ++_refreshes;
    final log = Repository.to.requestLog;

    final pending = await log.find(
      const RequestQuery(status: BunkerRequestStatus.pending),
    );
    final blockedCounts = <String, int>{
      for (final app in Repository.bunker.apps)
        app.appPubkey: await log.count(
          RequestQuery(
            appPubkey: app.appPubkey,
            status: BunkerRequestStatus.blocked,
          ),
        ),
    };
    final (logs, logsRead, hasMoreLogs) = await _readLogs(
      0,
      max(_logsRead, logsPageSize),
    );
    if (refresh != _refreshes) return;

    pendingRequests = pending.where(_hasApp).toList();
    _pendingCounts = {};
    for (final req in pendingRequests) {
      final appPubkey = req.originalRequest.appPubkey;
      _pendingCounts[appPubkey] = (_pendingCounts[appPubkey] ?? 0) + 1;
    }
    _blockedCounts = blockedCounts;
    _updateAppsWithRequests();
    this.logs = logs;
    _logsRead = logsRead;
    this.hasMoreLogs = hasMoreLogs;
    update();
  }

  Future<void> loadMoreLogs() async {
    if (_isLoadingLogs || !hasMoreLogs) return;
    _isLoadingLogs = true;
    final refresh = _refreshes;
    final (more, read, hasMore) = await _readLogs(_logsRead, logsPageSize);
    _isLoadingLogs = false;
    // a refresh read the logs again in the meantime: rebuild to ask for this page again
    if (refresh != _refreshes) return update();

    logs = [...logs, ...more];
    _logsRead += read;
    hasMoreLogs = hasMore;
    update();
  }

  Future<(List<BunkerRequest>, int, bool)> _readLogs(
    int offset,
    int limit,
  ) async {
    final page = await Repository.to.requestLog.find(
      const RequestQuery(),
      offset: offset,
      limit: limit + 1,
    );
    final hasMore = page.length > limit;
    final read = hasMore ? page.sublist(0, limit) : page;
    return (read.where(_hasApp).toList(), read.length, hasMore);
  }

  static bool _hasApp(BunkerRequest req) =>
      Repository.bunker.getApp(req.originalRequest) != null;

  void _updateAppsWithRequests() {
    appsWithRequests = getSortedApps(
      pendingCounts: _pendingCounts,
      blockedCounts: _blockedCounts,
      sortOption: sortOption,
      sortOrder: sortOrder,
      filterByAccount: filterByAccount,
    );
  }

  void toggleSort(AppSortOption option) {
    if (sortOption == option) {
      // Toggle order if same column clicked
      sortOrder = sortOrder == AppSortOrder.ascending
          ? AppSortOrder.descending
          : AppSortOrder.ascending;
    } else {
      // New column, reset to ascending
      sortOption = option;
      sortOrder = AppSortOrder.ascending;
    }
    _updateAppsWithRequests();
    update();
  }

  void setFilterByAccount(String? pubkey) {
    filterByAccount = pubkey;
    _updateAppsWithRequests();
    update();
  }

  @override
  void dispose() {
    Repository.to.removeListener(_refresh);
    Repository.to.requestLog.removeListener(_refresh);
    super.dispose();
  }

  Future<void> deleteAllLogs() =>
      Repository.to.requestLog.deleteWhere(const RequestQuery());
}
