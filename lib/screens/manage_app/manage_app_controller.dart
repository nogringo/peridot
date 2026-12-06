import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/manage_app/app_activity_controller.dart';
import 'package:peridot/screens/manage_app/switch_account_dialog.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/widgets/rule_dialog.dart';

class ManageAppController extends Controller {
  final Repository repository;

  /// See [App.id].
  final String appId;

  String selectedPubkey = "";

  App? get app => repository.bunker.appWithId(appId);

  static const requestsPageSize = 20;
  static const recentActivitySize = 5;

  int _pendingLimit = requestsPageSize;
  int _refreshes = 0;

  /// The newest pending requests of the app, see [showMorePending].
  List<BunkerRequest> pendingRequests = const [];
  int pendingCount = 0;

  /// The newest answered requests of the app, the others on its activity page.
  List<BunkerRequest> recentActivity = const [];

  bool get hasActivity => recentActivity.isNotEmpty;
  bool get hasMorePending => pendingCount > pendingRequests.length;

  ManageAppController(this.repository, this.appId) {
    selectedPubkey = app?.userPubkey ?? "";
    repository.requestLog.addListener(_refreshRequests);
    _refreshRequests();
  }

  @override
  void dispose() {
    repository.requestLog.removeListener(_refreshRequests);
    super.dispose();
  }

  Future<void> editRule(BuildContext context, Rule rule) async {
    final edited = await RuleDialog.show(
      context,
      rule: rule,
      isNew: false,
      app: app,
    );
    if (edited == null || app == null) return;

    repository.bunker.setRule(app: app!, rule: edited, replacing: rule);
    update();
    await repository.answerPendingRequests(app!, edited);
  }

  void deleteRule(Rule rule) {
    if (app == null) return;
    repository.bunker.removeRule(app: app!, rule: rule);
    update();
  }

  void enable() {
    repository.bunker.enableApp(app!);
    update();
  }

  void removeClientTagChange(bool value) {
    repository.bunker.updateApp(app!.copyWith(removeClientTag: value));
    update();
  }

  void listenOnUserPubkeyChange(bool value) {
    final app = this.app!;
    repository.bunker.updateApp(
      app.copyWith(connection: _listeningOnUserPubkey(app.connection, value)),
    );
    update();
  }

  static AppConnection _listeningOnUserPubkey(
    AppConnection connection,
    bool value,
  ) => switch (connection) {
    Nip46Connection() => connection.copyWith(listenOnUserPubkey: value),
    Nip55Connection() => connection,
  };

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
      !repository.signerAccounts.containsKey(app?.userPubkey);

  void switchAccount(BuildContext context) {
    final app = this.app!;
    final isSignerAccount = repository.signerAccounts.containsKey(
      selectedPubkey,
    );
    repository.bunker.updateApp(
      app.copyWith(
        userPubkey: selectedPubkey,
        connection: isSignerAccount
            ? _listeningOnUserPubkey(app.connection, false)
            : null,
      ),
    );
    update();
    Navigator.pop(context);
  }

  void openReqScreen(BuildContext context, AppRequest reqObj) {
    context.go(AppRoutes.appRequest(appId, reqObj.key));
  }

  void showMorePending() {
    _pendingLimit += requestsPageSize;
    _refreshRequests();
  }

  RequestQuery _query(BunkerRequestStatus status) =>
      RequestQuery(appId: appId, status: status);

  Future<void> _refreshRequests() async {
    final refresh = ++_refreshes;
    final log = repository.requestLog;

    final pendingQuery = _query(BunkerRequestStatus.pending);
    final pendingCount = await log.count(pendingQuery);
    final pending = await log.find(pendingQuery, limit: _pendingLimit);

    // The newest of each status, then the newest of them all.
    final recent = [
      for (final status in ActivityFilter.all.statuses)
        ...await log.find(_query(status), limit: recentActivitySize),
    ]..sort((a, b) => b.date.compareTo(a.date));
    if (refresh != _refreshes) return;

    pendingRequests = pending;
    this.pendingCount = pendingCount;
    recentActivity = recent.take(recentActivitySize).toList();
    update();
  }
}
