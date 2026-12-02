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

class ManageAppController extends Controller {
  final String appPubkey;

  String selectedPubkey = "";

  App? get app =>
      Repository.bunker.apps.where((a) => a.appPubkey == appPubkey).firstOrNull;

  static const requestsPageSize = 20;

  final Map<BunkerRequestStatus, int> _limits = {
    for (final status in BunkerRequestStatus.values) status: requestsPageSize,
  };
  Map<BunkerRequestStatus, List<BunkerRequest>> _requests = {};
  Map<BunkerRequestStatus, int> _counts = {};
  int _refreshes = 0;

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

  Future<void> rename(BuildContext context) async {
    if (app == null) return;
    await AppActions.rename(context, app!);
    update();
  }

  void deleteApp(BuildContext context) async {
    if (app == null) return;
    final deleted = await AppActions.delete(context, app!);
    if (deleted && context.mounted) Navigator.pop(context);
  }

  void updateAuthorisationMode(AuthorisationMode value) {
    Repository.bunker.updateApp(app!.copyWith(authorisationMode: value));
    update();
  }

  void appEnableChange(bool value) {
    AppActions.setEnabled(app!, value);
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

  Future<void> deleteRequest(String requestId) =>
      Repository.to.requestLog.delete([requestId]);

  /// Deletes every request of the app with [status], shown or not.
  Future<void> deleteAllRequests(BunkerRequestStatus status) => Repository
      .to
      .requestLog
      .deleteWhere(RequestQuery(appPubkey: appPubkey, status: status));

  /// The newest requests of the app with [status], see [showMore].
  List<BunkerRequest> requestsWith(BunkerRequestStatus status) =>
      _requests[status] ?? const [];

  int countOf(BunkerRequestStatus status) => _counts[status] ?? 0;

  bool hasMore(BunkerRequestStatus status) =>
      countOf(status) > requestsWith(status).length;

  void showMore(BunkerRequestStatus status) {
    _limits[status] = _limits[status]! + requestsPageSize;
    _refreshRequests();
  }

  Future<void> _refreshRequests() async {
    final refresh = ++_refreshes;
    final log = Repository.to.requestLog;
    final requests = <BunkerRequestStatus, List<BunkerRequest>>{};
    final counts = <BunkerRequestStatus, int>{};
    for (final status in BunkerRequestStatus.values) {
      final query = RequestQuery(appPubkey: appPubkey, status: status);
      counts[status] = await log.count(query);
      requests[status] = await log.find(query, limit: _limits[status]);
    }
    if (refresh != _refreshes) return;

    _requests = requests;
    _counts = counts;
    update();
  }
}
