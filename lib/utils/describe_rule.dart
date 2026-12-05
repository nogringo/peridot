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
