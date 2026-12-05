import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/manage_app/manage_app_controller.dart';
import 'package:peridot/widgets/border_area_view.dart';
import 'package:peridot/widgets/page_section.dart';
import 'package:peridot/widgets/permission_switch_tile.dart';

class PermissionsView extends StatelessWidget {
  final ManageAppController controller;

  const PermissionsView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final permissions = controller.app!.permissions;
    return PageSection(
      title: l10n.permissions,
      description: l10n.permissionsDescription,
      child: permissions.isEmpty
          ? BorderAreaView(
              padding: const EdgeInsets.all(16),
              child: Text(
                l10n.noPermissionsSet,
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
                  for (final permission in permissions)
                    PermissionSwitchTile(
                      permission: permission,
                      onToggle: () => controller.togglePermission(permission),
                      onForget: () => controller.forgetPermission(permission),
                    ),
                ],
              ),
            ),
    );
  }
}
