import 'package:flutter/services.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:flutter/widgets.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/screens/add_application/scan_nostr_connect_page.dart';
import 'package:peridot/services/notification_service.dart';
import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/utils/app_actions.dart';
import 'package:peridot/utils/rule_risk.dart';

class AddApplicationController extends Controller {
  final Repository repository;

  /// The app of the link that opened the page, null without a valid one.
  final NostrConnectUrl? linkedApp;

  final nostrConnectFieldController = TextEditingController();
  final appNameFieldController = TextEditingController();
  late String selectedPubkey;
  String? bunkerUrl;
  String? currentSecret;
  App? app;

  bool isNostrConnectConnecting = false;
  bool isNostrConnectUrlInvalid = false;

  bool get canConnectWithNostrConnect =>
      nostrConnectFieldController.text.trim().isNotEmpty &&
      !isNostrConnectConnecting;

  bool get canChooseAccount => repository.usersPubkeys.length > 1;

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

  bool get canChangeAccount =>
      canChooseAccount &&
      bunkerUrl != null &&
      !isConnected &&
      !isNostrConnectConnecting;

  bool get canAddApp => appNameFieldController.text.trim().isNotEmpty;

  AddApplicationController(this.repository, {String? link})
    : linkedApp = link == null ? null : NostrConnectUrl.tryParse(link) {
    nostrConnectFieldController.text = link ?? '';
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
    if (app case final current?) {
      app = repository.bunker.appWithId(current.id);
    }
  }

  void _prefillName() {
    if (app?.name case final name?) appNameFieldController.text = name;
  }

  void copyBunkerUrl() {
    if (bunkerUrl == null || bunkerUrl!.isEmpty) return;

    Clipboard.setData(ClipboardData(text: bunkerUrl!));
  }

  void selectAccount(String pubkey) {
    selectedPubkey = pubkey;
    update();
  }

  void chooseAccountStepDone() {
    bunkerUrl = repository.bunker.getBunkerUrl(
      userPubkey: selectedPubkey,
      requestedRule: requestedRule,
      onConnected: (app) {
        this.app = app;
        _prefillName();
        update();
        repository.update();
      },
    );
    update();
  }

  /// Goes back to the choice of the account, as long as no app is connected.
  void changeAccount() {
    if (!canChangeAccount) return;
    repository.bunker.cancelBunkerUrl(bunkerUrl!);
    bunkerUrl = null;
    update();
  }

  void connectWithNostrConnect() async {
    if (isNostrConnectConnecting) return;
    final nostrConnect = NostrConnectUrl.tryParse(
      nostrConnectFieldController.text.trim(),
    );
    if (nostrConnect == null) {
      isNostrConnectUrlInvalid = true;
      update();
      return;
    }

    isNostrConnectConnecting = true;
    update();

    app = await repository.bunker.connectApp(
      userPubkey: selectedPubkey,
      nostrConnect: nostrConnect,
      rules: nostrConnect.requestedPermissions.map(requestedRule).toList(),
    );

    isNostrConnectConnecting = false;
    _prefillName();
    update();
    repository.update();
  }

  Future<void> scanNostrConnect(BuildContext context) async {
    final url = await ScanNostrConnectPage.open(context);
    // An app may have connected with the bunker url meanwhile.
    if (url == null || !context.mounted || isConnected) return;
    nostrConnectFieldController.text = url;
    connectWithNostrConnect();
  }

  void onNostrConnectFieldChanged(String value) {
    isNostrConnectUrlInvalid = false;
    update();
  }

  void setRuleAction(Rule rule, RuleAction action) {
    if (app == null) return;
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
    NotificationService.to.requestAndroidPermission().ignore();

    if (context.mounted) Navigator.pop(context);
  }
}
