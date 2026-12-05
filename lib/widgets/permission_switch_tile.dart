import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/utils/translate_permission.dart';
import 'package:peridot/widgets/border_area_view.dart';

class PermissionSwitchTile extends StatelessWidget {
  final Permission permission;
  final VoidCallback onToggle;

  /// Adds a button that removes the permission, so that the trust level
  /// decides again.
  final VoidCallback? onForget;

  const PermissionSwitchTile({
    super.key,
    required this.permission,
    required this.onToggle,
    this.onForget,
  });

  @override
  Widget build(BuildContext context) {
    final description = describePermission(context, permission.command);
    final onForget = this.onForget;
    final tile = SwitchListTile(
      shape: borderAreaTileShape,
      contentPadding: onForget == null
          ? null
          : const EdgeInsetsDirectional.only(start: 16, end: 8),
      title: Text(translatePermission(context, permission.command)),
      subtitle: description == null ? null : Text(description),
      value: permission.isAllowed,
      onChanged: (_) => onToggle(),
    );
    if (onForget == null) return tile;

    return Row(
      children: [
        Expanded(child: tile),
        IconButton(
          tooltip: AppLocalizations.of(context)!.forgetPermission,
          onPressed: onForget,
          icon: Icon(Icons.remove_circle_outline),
        ),
      ],
    );
  }
}
