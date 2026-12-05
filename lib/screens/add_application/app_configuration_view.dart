import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/add_application/add_application_controller.dart';
import 'package:peridot/screens/add_application/permission_tile.dart';
import 'package:peridot/utils/describe_rule.dart';
import 'package:peridot/utils/nostr_kinds.dart';
import 'package:peridot/utils/rule_risk.dart';
import 'package:peridot/utils/translate_permission.dart';
import 'package:peridot/widgets/border_area_view.dart';
import 'package:peridot/widgets/page_section.dart';

// Every app gets them, and refusing them would only break its connection.
final _hiddenMethods = {
  Nip46Commands.connect.method,
  Nip46Commands.ping.method,
};

final _encryptionMethods = [
  for (final command in [
    Nip46Commands.nip44Encrypt,
    Nip46Commands.nip44Decrypt,
    Nip46Commands.nip04Encrypt,
    Nip46Commands.nip04Decrypt,
  ])
    command.method,
];

/// Risky ones first, so that their warnings show without scrolling.
int _bySigningOrder(Rule a, Rule b) {
  int riskRank(Rule rule) => RuleRisk.of(rule) == null ? 1 : 0;
  final byRisk = riskRank(a) - riskRank(b);
  return byRisk != 0 ? byRisk : (a.kind ?? -1).compareTo(b.kind ?? -1);
}

class AppConfigurationView extends StatelessWidget {
  final AddApplicationController controller;

  const AppConfigurationView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final app = controller.app;

    final account = <Rule>[];
    final encryption = <Rule>[];
    final signing = <Rule>[];
    for (final rule in app?.rules ?? const <Rule>[]) {
      if (_hiddenMethods.contains(rule.method)) continue;
      if (rule.method == Nip46Commands.signEvent.method) {
        signing.add(rule);
      } else if (_encryptionMethods.contains(rule.method)) {
        encryption.add(rule);
      } else {
        account.add(rule);
      }
    }
    encryption.sort(
      (a, b) => _encryptionMethods
          .indexOf(a.method)
          .compareTo(_encryptionMethods.indexOf(b.method)),
    );
    signing.sort(_bySigningOrder);
    final hasPermissions =
        account.isNotEmpty || encryption.isNotEmpty || signing.isNotEmpty;

    Widget methodTile(Rule rule) => PermissionTile(
      title: ruleTitle(context, rule),
      subtitle: describePermission(context, rule.method),
      action: rule.action,
      onChanged: (action) => controller.setRuleAction(rule, action),
    );

    Widget signingTile(Rule rule) {
      final kind = rule.kind;
      final risk = RuleRisk.of(rule);
      final isUnknownKind =
          kind != null &&
          NostrKinds.getDescription(context, kind) ==
              l10n.unknownEventKind(kind);
      return PermissionTile(
        title: kind == null ? l10n.anyEventKind : describeKind(context, kind),
        subtitle:
            risk?.describe(context) ??
            (isUnknownKind ? l10n.unknownKindDescription : null),
        isRisky: risk != null,
        action: rule.action,
        onChanged: (action) => controller.setRuleAction(rule, action),
      );
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 600),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.appName, style: textTheme.titleMedium),
            TextField(
              controller: controller.appNameFieldController,
              onChanged: (value) => controller.update(),
              decoration: InputDecoration(hintText: l10n.enterAppName),
            ),
            PageSection(
              title: l10n.requestedPermissions,
              description: hasPermissions ? l10n.permissionsLegend : null,
              child: hasPermissions
                  ? Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 16,
                        children: [
                          if (account.isNotEmpty)
                            _PermissionGroup(
                              title: l10n.permissionGroupAccount,
                              children: account.map(methodTile).toList(),
                            ),
                          if (encryption.isNotEmpty)
                            _PermissionGroup(
                              title: l10n.permissionGroupEncryption,
                              description:
                                  l10n.permissionGroupEncryptionDescription,
                              children: encryption.map(methodTile).toList(),
                            ),
                          if (signing.isNotEmpty)
                            _PermissionGroup(
                              title: l10n.permissionGroupSignEvents,
                              description:
                                  l10n.permissionDescription_sign_event,
                              children: signing.map(signingTile).toList(),
                            ),
                        ],
                      ),
                    )
                  : Text(
                      l10n.noSpecificPermissionsRequested,
                      style: TextStyle(fontStyle: FontStyle.italic),
                    ),
            ),
            if (app != null &&
                app.missingRules(allowEverythingRules).isNotEmpty) ...[
              SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => controller.allowEverything(context),
                  icon: Icon(Icons.done_all),
                  label: Text(l10n.allowEverything),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PermissionGroup extends StatelessWidget {
  final String title;
  final String? description;
  final List<Widget> children;

  const _PermissionGroup({
    required this.title,
    this.description,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final description = this.description;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: theme.textTheme.titleSmall),
        ),
        if (description != null)
          Text(
            description,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        SizedBox(height: 8),
        BorderAreaView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ],
    );
  }
}
