import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/add_application/add_application_controller.dart';
import 'package:peridot/widgets/rule_switch_tile.dart';

class AppConfigurationView extends StatelessWidget {
  final AddApplicationController controller;

  const AppConfigurationView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final app = controller.app;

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
            SizedBox(height: 16),
            Text(l10n.requestedPermissions, style: textTheme.titleMedium),
            SizedBox(height: 8),
            if (app != null && app.rules.isNotEmpty)
              Column(
                children: [
                  for (final rule in app.rules)
                    RuleSwitchTile(
                      rule: rule,
                      onToggle: () => controller.toggleRule(rule),
                    ),
                ],
              )
            else
              Text(
                l10n.noSpecificPermissionsRequested,
                style: TextStyle(fontStyle: FontStyle.italic),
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
            SizedBox(height: 32),
            FilledButton(
              onPressed: () => controller.finish(context),
              child: Text(l10n.finish),
            ),
          ],
        ),
      ),
    );
  }
}
