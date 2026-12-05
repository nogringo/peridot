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
import 'package:peridot/utils/app_actions.dart';
import 'package:peridot/widgets/rule_dialog.dart';

class ManageAppController extends Controller {
  final String appPubkey;

  String selectedPubkey = "";

  App? get app =>
      Repository.bunker.apps.where((a) => a.appPubkey == appPubkey).firstOrNull;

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

  Future<void> editRule(BuildContext context, Rule rule) async {
    final edited = await showDialog<Rule>(
      context: context,
      builder: (_) => RuleDialog(rule: rule, isNew: false, appName: app?.name),
    );
    if (edited == null || app == null) return;

    Repository.bunker.setRule(app: app!, rule: edited, replacing: rule);
    update();
    await Repository.to.answerPendingRequests(app!, edited);
  }

  void deleteRule(Rule rule) {
    if (app == null) return;
    Repository.bunker.removeRule(app: app!, rule: rule);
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

  RequestQuery _query(BunkerRequestStatus status) =>
      RequestQuery(appPubkey: appPubkey, status: status);

  Future<void> _refreshRequests() async {
    final refresh = ++_refreshes;
    final log = Repository.to.requestLog;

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
