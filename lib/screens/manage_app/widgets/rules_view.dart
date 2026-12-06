import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/manage_app/manage_app_controller.dart';
import 'package:peridot/utils/describe_rule.dart';
import 'package:peridot/widgets/border_area_view.dart';
import 'package:peridot/widgets/page_section.dart';
import 'package:peridot/widgets/rule_details.dart';

class RulesView extends StatelessWidget {
  final ManageAppController controller;

  const RulesView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final rules = controller.app!.rules;
    return PageSection(
      title: l10n.rules,
      description: l10n.rulesDescription,
      child: rules.isEmpty
          ? BorderAreaView(
              padding: const EdgeInsets.all(16),
              child: Text(
                l10n.noRules,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          : BorderAreaView(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final rule in rules)
                    _RuleTile(
                      rule: rule,
                      userPubkey: controller.app!.userPubkey,
                      onEdit: () => controller.editRule(context, rule),
                      onDelete: () => controller.deleteRule(rule),
                    ),
                ],
              ),
            ),
    );
  }
}

class _RuleTile extends StatelessWidget {
  final Rule rule;
  final String userPubkey;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _RuleTile({
    required this.rule,
    required this.userPubkey,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListTile(
      shape: borderAreaTileShape,
      contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 8),
      leading: _ActionIcon(action: rule.action),
      title: Text(ruleTitle(context, rule)),
      subtitle: RuleDetails.hasDetails(rule)
          ? RuleDetails(rule: rule, userPubkey: userPubkey)
          : null,
      trailing: IconButton(
        tooltip: l10n.deleteRule,
        onPressed: onDelete,
        icon: Icon(Icons.remove_circle_outline),
      ),
      onTap: onEdit,
    );
  }
}

/// The same look as the status of the requests the action gives.
class _ActionIcon extends StatelessWidget {
  final RuleAction action;

  const _ActionIcon({required this.action});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final (label, color, icon) = switch (action) {
      RuleAction.allow => (l10n.allow, colorScheme.primary, Icons.check_circle),
      RuleAction.reject => (l10n.reject, colorScheme.error, Icons.block),
      RuleAction.ask => (l10n.ruleAsk, colorScheme.tertiary, Icons.access_time),
    };
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Icon(icon, color: color, semanticLabel: label),
    );
  }
}
