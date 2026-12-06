import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';

/// What a permission to sign events lets an app do to the account: replace its
/// data, or ask relays to erase it.
enum RuleRisk {
  anyKind,
  profile,
  followList,
  deletion,
  vanish,
  relayList;

  /// Null when [rule] can neither replace nor erase the data of the account.
  static RuleRisk? of(Rule rule) {
    if (rule.method != Nip46Commands.signEvent.method) return null;
    return switch (rule.kind) {
      null => anyKind,
      0 => profile,
      3 => followList,
      5 => deletion,
      62 => vanish,
      10002 => relayList,
      _ => null,
    };
  }

  String describe(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return switch (this) {
      anyKind => l10n.riskAnyKind,
      profile => l10n.riskProfile,
      followList => l10n.riskFollowList,
      deletion => l10n.riskDeletion,
      vanish => l10n.riskVanish,
      relayList => l10n.riskRelayList,
    };
  }
}

/// [rule], set to ask when it is risky, see [RuleRisk].
Rule askIfRisky(Rule rule) =>
    RuleRisk.of(rule) == null ? rule : rule.copyWith(action: RuleAction.ask);

/// The rule a new app gets for a [permission] it asks for: allowed, unless it
/// is risky.
Rule requestedRule(String permission) =>
    askIfRisky(Rule.fromPermission(permission));
