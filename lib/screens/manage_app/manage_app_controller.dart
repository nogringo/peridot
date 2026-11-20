import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:nostr_bunker/nostr_bunker.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/manage_app/switch_account_dialog.dart';
import 'package:sembast/sembast.dart';

class ManageAppController extends Controller {
  final String appPubkey;
  final renameController = TextEditingController();
  final renameFocusNode = FocusNode();

  String selectedPubkey = "";

  App? get app =>
      Repository.bunker.apps.where((a) => a.appPubkey == appPubkey).firstOrNull;

  ManageAppController(this.appPubkey) {
    final app = this.app;
    if (app != null) {
      renameController.text =
          app.name ?? AppLocalizations.of(AppRoutes.context)!.unnamedApp;
      selectedPubkey = app.userPubkey;
    }

    // Listen to focus changes to auto-save
    renameFocusNode.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    renameFocusNode.removeListener(_onFocusChange);
    renameController.dispose();
    renameFocusNode.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (renameFocusNode.hasFocus) return;
    saveRename();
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

  void saveRename() async {
    if (app == null) return;

    final newName = renameController.text.trim();
    if (newName.isEmpty) {
      renameController.text =
          app!.name ?? AppLocalizations.of(AppRoutes.context)!.unnamedApp;
      return;
    }

    Repository.bunker.updateApp(app!.copyWith(name: newName));
    update();
  }

  void deleteApp(BuildContext context) async {
    if (app == null) return;

    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteApplication),
        content: Text(
          l10n.deleteApplicationConfirm(app!.name ?? l10n.unnamedApp),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await Repository.to.removeApp(app!);
      if (context.mounted) Navigator.pop(context);
    }
  }

  void updateAuthorisationMode(AuthorisationMode value) {
    Repository.bunker.updateApp(app!.copyWith(authorisationMode: value));
    update();
  }

  void appEnableChange(bool value) {
    if (value) {
      Repository.bunker.enableApp(app!);
    } else {
      Repository.bunker.disableApp(app!);
    }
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
