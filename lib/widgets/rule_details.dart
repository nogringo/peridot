import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/request/widgets/values_table.dart'
    show monospace;
import 'package:peridot/utils/describe_rule.dart';
import 'package:peridot/widgets/profile.dart';

bool isEncryption(String method) =>
    method == 'nip04_encrypt' || method == 'nip44_encrypt';

/// The label of the other party of [method]: the recipient of an encryption.
String otherPartyLabel(AppLocalizations l10n, String method) =>
    isEncryption(method) ? l10n.recipient : l10n.otherParty;

/// The profile name of [pubkey], or yourself when it is [userPubkey], the
/// account of the app.
class OtherPartyName extends StatelessWidget {
  final String pubkey;
  final String? userPubkey;

  const OtherPartyName({
    super.key,
    required this.pubkey,
    required this.userPubkey,
  });

  @override
  Widget build(BuildContext context) {
    if (pubkey == userPubkey) {
      return Text(AppLocalizations.of(context)!.yourself);
    }
    return ProfileName(pubkey: pubkey);
  }
}

/// The conditions of [rule] that its title leaves out, one per row with the
/// values in one column: its tags, its content and its other party.
class RuleDetails extends StatelessWidget {
  final Rule rule;

  /// The account of the app of [rule].
  final String? userPubkey;

  const RuleDetails({super.key, required this.rule, required this.userPubkey});

  static bool hasDetails(Rule rule) =>
      rule.tags.isNotEmpty || rule.content != null || rule.pubkey != null;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final content = rule.content;
    final pubkey = rule.pubkey;

    TableRow detail(String label, Widget value) => TableRow(
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: Text(
            label,
            style: TextStyle(color: colorScheme.onSurfaceVariant),
          ),
        ),
        DefaultTextStyle.merge(
          style: TextStyle(color: colorScheme.onSurface),
          child: value,
        ),
      ],
    );

    return Table(
      columnWidths: const {0: IntrinsicColumnWidth()},
      defaultVerticalAlignment: TableCellVerticalAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        for (final tag in rule.tags)
          detail(l10n.ruleTag(tag.first), TagValues(tag: tag)),
        if (content != null)
          detail(
            l10n.content,
            Text(
              content.isEmpty ? l10n.ruleEmptyContent : content,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        if (pubkey != null)
          detail(
            otherPartyLabel(l10n, rule.method),
            OtherPartyName(pubkey: pubkey, userPubkey: userPubkey),
          ),
      ],
    );
  }
}

/// The values of [tag] after its name on up to [maxLines] lines, with the
/// profile name of the pubkey of a `p` tag.
class TagValues extends StatelessWidget {
  final List<String> tag;
  final int maxLines;

  const TagValues({super.key, required this.tag, this.maxLines = 1});

  @override
  Widget build(BuildContext context) {
    final values = shortTagValues(tag);
    final pubkey = tag.elementAtOrNull(1);
    if (!const {'p', 'P'}.contains(tag.first) ||
        pubkey == null ||
        !isHexKey(pubkey)) {
      return _line(TextSpan(text: values.join(_separator), style: monospace));
    }
    final rest = values.skip(1);
    return ProfileBuilder(
      pubkey: pubkey,
      builder: (context, profile) => _line(
        TextSpan(
          children: [
            TextSpan(text: profile?.name ?? shortNpub(pubkey)),
            if (rest.isNotEmpty)
              TextSpan(
                text: '$_separator${rest.join(_separator)}',
                style: monospace,
              ),
          ],
        ),
      ),
    );
  }

  static const _separator = '  ';

  Widget _line(TextSpan span) =>
      Text.rich(span, maxLines: maxLines, overflow: TextOverflow.ellipsis);
}
