import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/utils/app_actions.dart';

// Popup menus, not MenuAnchor: a MenuAnchor menu that overflows the window
// sticks to its edge, while a popup menu keeps 8 away from it.

enum _AppMenuAction { rename, toggleEnabled, delete }

List<PopupMenuEntry<_AppMenuAction>> _menuItems(BuildContext context, App app) {
  final l10n = AppLocalizations.of(context)!;
  final error = Theme.of(context).colorScheme.error;

  PopupMenuItem<_AppMenuAction> item(
    _AppMenuAction action,
    IconData icon,
    String label, {
    Color? color,
  }) => PopupMenuItem(
    value: action,
    child: Row(
      children: [
        Icon(icon, size: 20, color: color),
        SizedBox(width: 8),
        Text(label, style: TextStyle(color: color)),
      ],
    ),
  );

  return [
    item(_AppMenuAction.rename, Icons.edit_outlined, l10n.rename),
    item(
      _AppMenuAction.toggleEnabled,
      app.isEnabled ? Icons.block : Icons.check_circle_outline,
      app.isEnabled ? l10n.disableApp : l10n.enableApp,
    ),
    PopupMenuDivider(),
    item(
      _AppMenuAction.delete,
      Icons.delete_outline,
      l10n.delete,
      color: error,
    ),
  ];
}

Future<void> _run(
  BuildContext context,
  App app,
  _AppMenuAction? action,
  VoidCallback? onDeleted,
) async {
  switch (action) {
    case _AppMenuAction.rename:
      await AppActions.rename(context, app);
    case _AppMenuAction.toggleEnabled:
      AppActions.setEnabled(app, !app.isEnabled);
    case _AppMenuAction.delete:
      if (await AppActions.delete(context, app)) onDeleted?.call();
    case null:
      break;
  }
}

/// Opens the actions on [app] at [globalPosition], such as on a right click.
Future<void> showAppMenu(
  BuildContext context,
  App app,
  Offset globalPosition,
) async {
  final overlay =
      Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
  final position = overlay.globalToLocal(globalPosition);
  final action = await showMenu<_AppMenuAction>(
    context: context,
    position: RelativeRect.fromRect(
      position & Size.zero,
      Offset.zero & overlay.size,
    ),
    items: _menuItems(context, app),
  );
  if (context.mounted) await _run(context, app, action, null);
}

/// Opens the actions on [app] from a "more" button, such as in a title bar.
class AppMenuButton extends StatelessWidget {
  final App app;

  /// Called after the user confirmed and the app was deleted, when this
  /// button may already be gone.
  final VoidCallback? onDeleted;

  const AppMenuButton({super.key, required this.app, this.onDeleted});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_AppMenuAction>(
      icon: Icon(Icons.more_vert),
      position: PopupMenuPosition.under,
      itemBuilder: (context) => _menuItems(context, app),
      onSelected: (action) => _run(context, app, action, onDeleted),
    );
  }
}
