import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';

/// What a permission lets an app do to the account: replace its data, ask
/// relays to erase it, or read its messages.
enum RuleRisk {
  anyKind,
  profile,
  followList,
  deletion,
  vanish,
  relayList,
  muteList,
  dmRelayList,
  nutzapSettings,
  cashuWallet,
  decryption;

  /// Null when [rule] does none of it. Decrypting with a single other party
  /// is no risk.
  static RuleRisk? of(Rule rule) =>
      switch (Nip46Commands.fromMethod(rule.method)) {
        Nip46Commands.signEvent => switch (rule.kind) {
          null => anyKind,
          0 => profile,
          3 => followList,
          5 => deletion,
          62 => vanish,
          10000 => muteList,
          10002 => relayList,
          10019 => nutzapSettings,
          10050 => dmRelayList,
          17375 => cashuWallet,
          _ => null,
        },
        Nip46Commands.nip04Decrypt ||
        Nip46Commands.nip44Decrypt => rule.pubkey == null ? decryption : null,
        _ => null,
      };

  String describe(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return switch (this) {
      anyKind => l10n.riskAnyKind,
      profile => l10n.riskProfile,
      followList => l10n.riskFollowList,
      deletion => l10n.riskDeletion,
      vanish => l10n.riskVanish,
      relayList => l10n.riskRelayList,
      muteList => l10n.riskMuteList,
      dmRelayList => l10n.riskDmRelayList,
      nutzapSettings => l10n.riskNutzapSettings,
      cashuWallet => l10n.riskCashuWallet,
      decryption => l10n.permissionDescription_decrypt,
    };
  }
}

/// [rule], set to ask when it is risky, see [RuleRisk].
Rule askIfRisky(Rule rule) =>
    RuleRisk.of(rule) == null ? rule : rule.copyWith(action: RuleAction.ask);

// They let an app neither read, publish nor replace anything of the account.
final _harmlessMethods = {
  for (final command in [
    Nip46Commands.connect,
    Nip46Commands.ping,
    Nip46Commands.getPublicKey,
    Nip46Commands.nip04Encrypt,
    Nip46Commands.nip44Encrypt,
  ])
    command.method,
};

/// The rule a new app gets for a [permission] it asks for: to ask the user,
/// unless it is harmless. A permission covers a whole kind, more than the app
/// needs.
Rule requestedRule(String permission) {
  final rule = Rule.fromPermission(permission);
  return _harmlessMethods.contains(rule.method)
      ? rule
      : rule.copyWith(action: RuleAction.ask);
}
