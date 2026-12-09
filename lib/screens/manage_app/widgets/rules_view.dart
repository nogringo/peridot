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
                      app: controller.app!,
                      uses: controller.repository.bunker.ruleUses(
                        controller.app!,
                        rule,
                      ),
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
  final App app;

  /// See [Bunker.ruleUses].
  final int? uses;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _RuleTile({
    required this.rule,
    required this.app,
    required this.uses,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final limits = [
      if (rule.expiresAt case final end?)
        describeEnd(
          context,
          l10n.ruleUntil(formatRuleEnd(context, end)),
          app.decidingRuleFor(rule, time: end),
        ),
      if (rule.quota case final quota? when rule.action == RuleAction.allow)
        l10n.ruleQuotaUses(quota.count, uses ?? 0, quota.period.name),
    ];
    final hasDetails = RuleDetails.hasDetails(rule);
    final hasSubtitle = hasDetails || limits.isNotEmpty;
    final delete = IconButton(
      tooltip: l10n.deleteRule,
      onPressed: onDelete,
      icon: Icon(Icons.remove_circle_outline),
    );
    // like a three-line list item: icons beside the title, 12dp padding
    return ListTile(
      shape: borderAreaTileShape,
      contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 8),
      titleAlignment: hasSubtitle ? ListTileTitleAlignment.top : null,
      minVerticalPadding: hasSubtitle ? 12 : null,
      leading: _ActionIcon(action: rule.action),
      title: Text(ruleTitle(context, rule)),
      subtitle: hasSubtitle
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hasDetails)
                  RuleDetails(rule: rule, userPubkey: app.userPubkey),
                for (final limit in limits) Text(limit),
              ],
            )
          : null,
      trailing: hasSubtitle
          // centers the icon, not its 48dp tap target, on the title
          ? Transform.translate(offset: const Offset(0, -12), child: delete)
          : delete,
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
    final label = actionLabel(l10n, action);
    final icon = switch (action) {
      RuleAction.allow => Icons.check_circle,
      RuleAction.reject => Icons.block,
      RuleAction.ask => Icons.access_time,
    };
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Icon(
        icon,
        color: actionColors(Theme.of(context).colorScheme, action).color,
        semanticLabel: label,
      ),
    );
  }
}
