import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/manage_app/switch_account_dialog.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/utils/app_actions.dart';

/// The answered requests that the activity of an app shows.
enum ActivityFilter {
  all([BunkerRequestStatus.processed, BunkerRequestStatus.blocked]),
  allowed([BunkerRequestStatus.processed]),
  blocked([BunkerRequestStatus.blocked]);

  final List<BunkerRequestStatus> statuses;

  const ActivityFilter(this.statuses);
}

class ManageAppController extends Controller {
  final String appPubkey;

  String selectedPubkey = "";

  App? get app =>
      Repository.bunker.apps.where((a) => a.appPubkey == appPubkey).firstOrNull;

  static const requestsPageSize = 20;

  int _pendingLimit = requestsPageSize;
  int _activityLimit = requestsPageSize;
  int _refreshes = 0;

  /// The newest pending requests of the app, see [showMorePending].
  List<BunkerRequest> pendingRequests = const [];
  int pendingCount = 0;

  ActivityFilter activityFilter = ActivityFilter.all;

  /// The newest answered requests of [activityFilter], see [showMoreActivity].
  List<BunkerRequest> activity = const [];
  int activityCount = 0;

  /// Whether the app has answered requests, whatever [activityFilter] shows.
  bool hasActivity = false;

  bool get hasMorePending => pendingCount > pendingRequests.length;
  bool get hasMoreActivity => activityCount > activity.length;

  ManageAppController(this.appPubkey) {
    selectedPubkey = app?.userPubkey ?? "";
    Repository.to.requestLog.addListener(_refreshRequests);
    _refreshRequests();
  }

  @override
  void dispose() {
    Repository.to.requestLog.removeListener(_refreshRequests);
    super.dispose();
  }

  void togglePermission(Permission permission) {
    if (app == null) return;

    if (permission.isAllowed) {
      Repository.bunker.rejectForever(command: permission.command, app: app!);
    } else {
      Repository.bunker.allowForever(command: permission.command, app: app!);
    }
    update();
  }

  void forgetPermission(Permission permission) {
    if (app == null) return;
    Repository.bunker.forgetPermission(command: permission.command, app: app!);
    update();
  }

  void enable() {
    AppActions.setEnabled(app!, true);
    update();
  }

  void updateAuthorisationMode(AuthorisationMode value) {
    Repository.bunker.updateApp(app!.copyWith(authorisationMode: value));
    update();
  }

  void removeClientTagChange(bool value) {
    Repository.bunker.updateApp(app!.copyWith(removeClientTag: value));
    update();
  }

  void listenOnUserPubkeyChange(bool value) {
    Repository.bunker.updateApp(app!.copyWith(listenOnUserPubkey: value));
    update();
  }

  void openSwitchAccountDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => SwitchAccountDialog(controller: this),
    );
  }

  void selectAccount(String pubkey) {
    selectedPubkey = pubkey;
    update();
  }

  /// Each request sent to the user pubkey would go through the signer.
  bool get canListenOnUserPubkey =>
      !Repository.to.signerAccounts.containsKey(app?.userPubkey);

  void switchAccount(BuildContext context) {
    final isSignerAccount = Repository.to.signerAccounts.containsKey(
      selectedPubkey,
    );
    Repository.bunker.updateApp(
      app!.copyWith(
        userPubkey: selectedPubkey,
        listenOnUserPubkey: isSignerAccount ? false : null,
      ),
    );
    update();
    Navigator.pop(context);
  }

  void openReqScreen(BuildContext context, Nip46Request reqObj) {
    context.go(AppRoutes.appRequest(reqObj.appPubkey, reqObj.id));
  }

  void showMorePending() {
    _pendingLimit += requestsPageSize;
    _refreshRequests();
  }

  void showMoreActivity() {
    _activityLimit += requestsPageSize;
    _refreshRequests();
  }

  void filterActivity(ActivityFilter filter) {
    activityFilter = filter;
    _activityLimit = requestsPageSize;
    update();
    _refreshRequests();
  }

  /// Deletes every request of [activityFilter], shown or not.
  Future<void> deleteActivity() async {
    for (final status in activityFilter.statuses) {
      await Repository.to.requestLog.deleteWhere(_query(status));
    }
  }

  RequestQuery _query(BunkerRequestStatus status) =>
      RequestQuery(appPubkey: appPubkey, status: status);

  Future<void> _refreshRequests() async {
    final refresh = ++_refreshes;
    final log = Repository.to.requestLog;

    final pendingQuery = _query(BunkerRequestStatus.pending);
    final pendingCount = await log.count(pendingQuery);
    final pending = await log.find(pendingQuery, limit: _pendingLimit);

    final filter = activityFilter;
    final limit = _activityLimit;
    final answeredCounts = {
      for (final status in ActivityFilter.all.statuses)
        status: await log.count(_query(status)),
    };
    // The newest of each status, then the newest of them all.
    final activity = [
      for (final status in filter.statuses)
        ...await log.find(_query(status), limit: limit),
    ]..sort((a, b) => b.date.compareTo(a.date));
    if (refresh != _refreshes) return;

    pendingRequests = pending;
    this.pendingCount = pendingCount;
    this.activity = activity.take(limit).toList();
    activityCount = filter.statuses.fold(
      0,
      (sum, status) => sum + answeredCounts[status]!,
    );
    hasActivity = answeredCounts.values.any((count) => count > 0);
    if (!hasActivity) activityFilter = ActivityFilter.all;
    update();
  }
}
