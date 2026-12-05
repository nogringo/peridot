import 'package:flutter/services.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/utils/toast_utils.dart';
import 'package:flutter/widgets.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/storage/app_storage.dart';

class AddApplicationController extends Controller {
  final nostrConnectFieldController = TextEditingController();
  final appNameFieldController = TextEditingController();
  late String selectedPubkey;
  String? bunkerUrl;
  String? currentSecret;
  App? app;

  bool isNostrConnectConnecting = false;
  AuthorisationMode appAuthorisationMode =
      AuthorisationMode.allowCommonRequests;

  bool get hasNostrConnectURL {
    try {
      NostrConnectUrl.fromUrl(nostrConnectFieldController.text.trim());
      return true;
    } catch (e) {
      return false;
    }
  }

  bool get canContinue {
    if (currentStep == 0) return true;

    return false;
  }

  int get currentStep {
    if (bunkerUrl == null) {
      if (Repository.to.usersPubkeys.length == 1) {
        chooseAccountStepDone();
        return 1;
      }
      return 0;
    }
    if (app == null) return 1;
    return 2;
  }

  bool get isConnected => app != null;

  bool get canAddApp => appNameFieldController.text.trim().isNotEmpty;

  AddApplicationController() {
    selectedPubkey = Repository.to.usersPubkeys.first;
    if (Repository.to.usersPubkeys.length == 1) {
      chooseAccountStepDone();
    }
  }

  @override
  void dispose() {
    if (bunkerUrl != null) Repository.bunker.cancelBunkerUrl(bunkerUrl!);
    nostrConnectFieldController.dispose();
    appNameFieldController.dispose();
    super.dispose();
  }

  void _reloadApp() {
    final bunkerPubkey = app?.bunkerPubkey;
    app = Repository.bunker.apps
        .where((app) => app.bunkerPubkey == bunkerPubkey)
        .firstOrNull;
  }

  void copyBunkerUrl() {
    if (bunkerUrl == null || bunkerUrl!.isEmpty) return;

    Clipboard.setData(ClipboardData(text: bunkerUrl!));
    showCopyToast();
  }

  void selectAccount(String pubkey) {
    selectedPubkey = pubkey;
    update();
  }

  void setAuthorisationMode(AuthorisationMode mode) {
    appAuthorisationMode = mode;
    update();
  }

  void chooseAccountStepDone() {
    bunkerUrl = Repository.bunker.getBunkerUrl(
      userPubkey: selectedPubkey,
      onConnected: (app) {
        this.app = app;
        update();
        Repository.to.update();
      },
    );
    update();
  }

  void connectWithNostrConnect() async {
    isNostrConnectConnecting = true;
    update();

    final nostrConnect = NostrConnectUrl.fromUrl(
      nostrConnectFieldController.text.trim(),
    );
    app = await Repository.bunker.connectApp(
      userPubkey: selectedPubkey,
      nostrConnect: nostrConnect,
      // Granted until the user turns them off on the next step
      permissions: [
        for (final command in nostrConnect.requestedPermissions)
          Permission(command: command),
      ],
    );

    isNostrConnectConnecting = false;

    if (app!.name != null) {
      appNameFieldController.text = app!.name!;
    }

    update();
    Repository.to.update();
  }

  void onNostrConnectFieldChanged(String value) {
    update();
  }

  void togglePermission(Permission permission) {
    if (app == null) return;
    if (permission.isAllowed) {
      Repository.bunker.rejectForever(command: permission.command, app: app!);
    } else {
      Repository.bunker.allowForever(command: permission.command, app: app!);
    }
    _reloadApp();
    update();
  }

  void finish(BuildContext context) async {
    final newName = appNameFieldController.text;
    Repository.bunker.updateApp(
      app!.copyWith(
        isEnabled: true,
        name: newName.isNotEmpty ? newName : null,
        authorisationMode: appAuthorisationMode,
      ),
    );
    _reloadApp();
    if (app == null) return;

    final requests = [
      for (final status in [
        BunkerRequestStatus.pending,
        BunkerRequestStatus.blocked,
      ])
        ...await Repository.to.requestLog.find(
          RequestQuery(appPubkey: app!.appPubkey, status: status),
        ),
    ];
    for (final req in requests) {
      final request = req.originalRequest;
      if (app!.decide(request.commandString) case (
        isAllowed: true,
        :final decision,
      )) {
        Repository.bunker.processRequest(request, decision: decision);
      }
    }

    Repository.to.update();

    if (context.mounted) Navigator.pop(context);
  }
}
