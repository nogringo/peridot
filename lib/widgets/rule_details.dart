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

/// The conditions of [rule] that its title leaves out, one per line: its
/// tags, its content and its other party.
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
    final content = rule.content;
    final pubkey = rule.pubkey;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final tag in rule.tags)
          _Detail(
            label: l10n.ruleTag(tag.first),
            value: TagValues(tag: tag),
          ),
        if (content != null)
          _Detail(
            label: l10n.content,
            value: Text(
              content.isEmpty ? l10n.ruleEmptyContent : content,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        if (pubkey != null)
          _Detail(
            label: otherPartyLabel(l10n, rule.method),
            value: OtherPartyName(pubkey: pubkey, userPubkey: userPubkey),
          ),
      ],
    );
  }
}

/// The values of [tag] after its name on one line, with the profile name of
/// the pubkey of a `p` tag.
class TagValues extends StatelessWidget {
  final List<String> tag;

  const TagValues({super.key, required this.tag});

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

  static Widget _line(TextSpan span) =>
      Text.rich(span, maxLines: 1, overflow: TextOverflow.ellipsis);
}

class _Detail extends StatelessWidget {
  final String label;
  final Widget value;

  const _Detail({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text(
          label,
          style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
        ),
        Flexible(child: value),
      ],
    );
  }
}
