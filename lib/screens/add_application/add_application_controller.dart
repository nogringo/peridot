import 'package:flutter/services.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/utils/toast_utils.dart';
import 'package:flutter/widgets.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/utils/app_actions.dart';

class AddApplicationController extends Controller {
  final Repository repository;
  final nostrConnectFieldController = TextEditingController();
  final appNameFieldController = TextEditingController();
  late String selectedPubkey;
  String? bunkerUrl;
  String? currentSecret;
  App? app;

  bool isNostrConnectConnecting = false;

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
      if (repository.usersPubkeys.length == 1) {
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

  AddApplicationController(this.repository) {
    selectedPubkey = repository.usersPubkeys.first;
    if (repository.usersPubkeys.length == 1) {
      chooseAccountStepDone();
    }
  }

  @override
  void dispose() {
    if (bunkerUrl != null) repository.bunker.cancelBunkerUrl(bunkerUrl!);
    nostrConnectFieldController.dispose();
    appNameFieldController.dispose();
    super.dispose();
  }

  void _reloadApp() {
    final bunkerPubkey = app?.bunkerPubkey;
    app = repository.bunker.apps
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

  void chooseAccountStepDone() {
    bunkerUrl = repository.bunker.getBunkerUrl(
      userPubkey: selectedPubkey,
      onConnected: (app) {
        this.app = app;
        update();
        repository.update();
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
    app = await repository.bunker.connectApp(
      userPubkey: selectedPubkey,
      nostrConnect: nostrConnect,
      // Granted until the user turns them off on the next step
      rules: [
        for (final permission in nostrConnect.requestedPermissions)
          Rule.fromPermission(permission),
      ],
    );

    isNostrConnectConnecting = false;

    if (app!.name != null) {
      appNameFieldController.text = app!.name!;
    }

    update();
    repository.update();
  }

  void onNostrConnectFieldChanged(String value) {
    update();
  }

  void toggleRule(Rule rule) {
    if (app == null) return;
    final action = rule.action == RuleAction.allow
        ? RuleAction.reject
        : RuleAction.allow;
    repository.bunker.setRule(
      app: app!,
      rule: rule.copyWith(action: action),
    );
    _reloadApp();
    update();
  }

  Future<void> allowEverything(BuildContext context) async {
    if (app == null) return;
    await AppActions.allowEverything(context, app!);
    _reloadApp();
    update();
  }

  void finish(BuildContext context) async {
    final newName = appNameFieldController.text;
    repository.bunker.updateApp(
      app!.copyWith(isEnabled: true, name: newName.isNotEmpty ? newName : null),
    );
    _reloadApp();
    if (app == null) return;

    final requests = [
      for (final status in [
        BunkerRequestStatus.pending,
        BunkerRequestStatus.blocked,
      ])
        ...await repository.requestLog.find(
          RequestQuery(appId: app!.id, status: status),
        ),
    ];
    for (final req in requests) {
      final request = req.originalRequest;
      if (app!.decide(request) case (isAllowed: true, :final decision)) {
        repository.bunker.processRequest(request, decision: decision);
      }
    }

    repository.update();

    if (context.mounted) Navigator.pop(context);
  }
}
