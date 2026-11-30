import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:nostr_bunker/nostr_bunker.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/manage_app/switch_account_dialog.dart';
import 'package:peridot/utils/app_actions.dart';
import 'package:sembast/sembast.dart';

class ManageAppController extends Controller {
  final String appPubkey;

  String selectedPubkey = "";

  App? get app =>
      Repository.bunker.apps.where((a) => a.appPubkey == appPubkey).firstOrNull;

  ManageAppController(this.appPubkey) {
    selectedPubkey = app?.userPubkey ?? "";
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

  void switchAccount(BuildContext context) {
    Repository.bunker.updateApp(app!.copyWith(userPubkey: selectedPubkey));
    update();
    Navigator.pop(context);
  }

  void openReqScreen(BuildContext context, Nip46Request reqObj) {
    context.go(AppRoutes.appRequest(reqObj.appPubkey, reqObj.id));
  }

  Future<void> deleteRequest(String requestId) async {
    final requestsStore = stringMapStoreFactory.store('requests');
    await requestsStore.record(requestId).delete(Repository.to.db);
  }

  Future<void> deleteAllRequests(List<BunkerRequest> requests) async {
    final requestsStore = stringMapStoreFactory.store('requests');
    final db = Repository.to.db;

    final recordKeys = requests.map((req) => req.originalRequest.id).toList();
    await requestsStore.records(recordKeys).delete(db);
  }
}
