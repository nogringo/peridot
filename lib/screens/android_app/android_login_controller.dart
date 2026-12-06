import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/services/android_signer.dart';
import 'package:peridot/utils/rule_risk.dart';

class AndroidLoginController extends Controller {
  final AndroidSigner signer;
  final AndroidCall call;

  bool isLoading = true;

  /// Null when the app was uninstalled since.
  AndroidAppInfo? info;

  late String selectedPubkey;

  /// What the app asks for, as it already has it or as a new app gets it.
  late List<Rule> rules;

  AndroidLoginController(this.signer, this.call) {
    final accounts = _repository.usersPubkeys;
    selectAccount(
      call.account ??
          accounts.firstWhere(
            (pubkey) => _appOf(pubkey) != null,
            orElse: () => accounts.first,
          ),
    );
    _loadInfo();
  }

  Repository get _repository => signer.repository;

  Iterable<String> get accounts => switch (call.account) {
    final account? => [account],
    null => _repository.usersPubkeys,
  };

  App? _appOf(String pubkey) =>
      _repository.bunker.appWithId(call.request.connection.appId(pubkey));

  Future<void> _loadInfo() async {
    info = await AndroidSigner.appInfo(call.request.connection.package);
    isLoading = false;
    update();
  }

  void selectAccount(String pubkey) {
    selectedPubkey = pubkey;
    rules = [];
    for (final permission in call.permissions) {
      final rule = requestedRule(permission);
      if (!Nip55Transport.supports(rule.method)) continue;
      if (rules.any(rule.hasSameConditions)) continue;
      rules.add(
        _appOf(pubkey)?.rules.where(rule.hasSameConditions).firstOrNull ?? rule,
      );
    }
    update();
  }

  void setRuleAction(Rule rule, RuleAction action) {
    rules[rules.indexOf(rule)] = rule.copyWith(action: action);
    update();
  }

  void connect() {
    final known = _appOf(selectedPubkey)?.rules ?? const [];
    signer.connect(
      call,
      userPubkey: selectedPubkey,
      info: info,
      rules: [
        for (final rule in rules)
          if (!known.contains(rule)) rule,
      ],
    );
  }

  void refuse() => signer.refuse(call);
}
