import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/add_application/add_application_controller.dart';
import 'package:peridot/screens/add_application/requested_permissions_view.dart';
import 'package:peridot/widgets/app_avatar.dart';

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
            Row(
              spacing: 16,
              children: [
                if (app != null) AppAvatar(app: app),
                Expanded(
                  child: TextField(
                    controller: controller.appNameFieldController,
                    onChanged: (value) => controller.update(),
                    decoration: InputDecoration(hintText: l10n.enterAppName),
                  ),
                ),
              ],
            ),
            RequestedPermissionsView(
              rules: app?.rules ?? const [],
              onActionChanged: controller.setRuleAction,
            ),
            if (app != null &&
                app.missingRules(allowEverythingRules).isNotEmpty) ...[
              SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => controller.allowEverything(context),
                  icon: Icon(Icons.verified_user_outlined),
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
