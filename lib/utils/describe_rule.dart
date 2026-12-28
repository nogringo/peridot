import 'package:dostr_nip19/dostr_nip19.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/utils/nostr_kinds.dart';
import 'package:peridot/utils/translate_permission.dart';

/// The method of [rule] with its kind, such as `Sign Event: Short Text Note`.
String ruleTitle(BuildContext context, Rule rule) => translatePermission(
  context,
  rule.kind == null ? rule.method : '${rule.method}:${rule.kind}',
);

/// The label of [action], as on its button.
String actionLabel(AppLocalizations l10n, RuleAction action) =>
    switch (action) {
      RuleAction.allow => l10n.allow,
      RuleAction.reject => l10n.reject,
      RuleAction.ask => l10n.ruleAsk,
    };

/// The color of [action] and the color to draw on it, as on its icon.
({Color color, Color onColor}) actionColors(
  ColorScheme colorScheme,
  RuleAction action,
) => switch (action) {
  RuleAction.allow => (
    color: colorScheme.primary,
    onColor: colorScheme.onPrimary,
  ),
  RuleAction.reject => (color: colorScheme.error, onColor: colorScheme.onError),
  RuleAction.ask => (
    color: colorScheme.tertiary,
    onColor: colorScheme.onTertiary,
  ),
};

/// When a rule ends, such as `Dec 6 3:30 PM`.
String formatRuleEnd(BuildContext context, DateTime date) {
  final locale = AppLocalizations.of(context)!.localeName;
  return DateFormat.MMMd(locale).add_jm().format(date);
}

/// [end], such as `For 1 hour`, then what [after], the rule that decides the
/// requests of a rule once it ends, does with them.
String describeEnd(BuildContext context, String end, Rule? after) {
  final l10n = AppLocalizations.of(context)!;
  return switch (after) {
    Rule(action: RuleAction.allow) => l10n.ruleEndAllows(
      end,
      ruleTitle(context, after),
    ),
    Rule(action: RuleAction.reject) => l10n.ruleEndRejects(
      end,
      ruleTitle(context, after),
    ),
    Rule(action: RuleAction.ask) || null => l10n.ruleEndAsks(end),
  };
}

/// Such as `1 hour`, in the largest unit that counts it whole.
String describeDuration(AppLocalizations l10n, Duration duration) {
  if (duration.inDays >= 7 && duration.inDays % 7 == 0) {
    return l10n.durationWeeks(duration.inDays ~/ 7);
  }
  if (duration.inHours >= 24 && duration.inHours % 24 == 0) {
    return l10n.durationDays(duration.inDays);
  }
  if (duration.inMinutes >= 60 && duration.inMinutes % 60 == 0) {
    return l10n.durationHours(duration.inHours);
  }
  return l10n.durationMinutes(duration.inMinutes);
}

/// Such as `Short Text Note (kind 1)`, or the unknown kind on its own.
String describeKind(BuildContext context, int kind) {
  final l10n = AppLocalizations.of(context)!;
  final description = NostrKinds.getDescription(context, kind);
  return description == l10n.unknownEventKind(kind)
      ? description
      : l10n.kindWithNumber(description, kind);
}

final _hexKey = RegExp(r'^[0-9a-f]{64}$');

/// Whether [value] is an event id or a pubkey in hex.
bool isHexKey(String value) => _hexKey.hasMatch(value);

/// The values of [tag] after its name, with event ids and pubkeys shortened.
List<String> shortTagValues(List<String> tag) => [
  for (final value in tag.skip(1))
    isHexKey(value)
        ? '${value.substring(0, 8)}...${value.substring(60)}'
        : value,
];

final _unixSeconds = RegExp(r'^\d{10}$');

/// What [tag] means, when its name and its values do not tell.
String? tagNote(AppLocalizations l10n, List<String> tag) => switch (tag) {
  ['-'] => l10n.protectedTagNote, // NIP-70
  // NIP-C1
  ['expiry', final value] when _unixSeconds.hasMatch(value) =>
    DateFormat.yMMMMd(l10n.localeName)
        .add_Hms()
        .format(DateTime.fromMillisecondsSinceEpoch(int.parse(value) * 1000)),
  // NIP-C1, while the delegation tag of NIP-26 has more values
  ['delegation', final pubkey] when isHexKey(pubkey) => l10n.delegationTagNote(
    Npub(pubkey).encode(),
  ),
  _ => null,
};
