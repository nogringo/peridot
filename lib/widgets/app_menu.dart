import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/utils/app_actions.dart';
import 'package:peridot/widgets/context_menu.dart';

enum _AppMenuAction { rename, toggleEnabled, allowEverything, delete }

List<PopupMenuEntry<_AppMenuAction>> _menuItems(BuildContext context, App app) {
  final l10n = AppLocalizations.of(context)!;
  final error = Theme.of(context).colorScheme.error;
  return [
    iconMenuItem(_AppMenuAction.rename, Icons.edit_outlined, l10n.rename),
    iconMenuItem(
      _AppMenuAction.toggleEnabled,
      app.isEnabled ? Icons.block : Icons.check_circle_outline,
      app.isEnabled ? l10n.disableApp : l10n.enableApp,
    ),
    if (app.missingRules(allowEverythingRules).isNotEmpty)
      iconMenuItem(
        _AppMenuAction.allowEverything,
        Icons.verified_user_outlined,
        l10n.allowEverything,
      ),
    PopupMenuDivider(),
    iconMenuItem(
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
      AppActions.setEnabled(context, app, !app.isEnabled);
    case _AppMenuAction.allowEverything:
      await AppActions.allowEverything(context, app);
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
  final action = await showMenuAt(
    context,
    globalPosition,
    _menuItems(context, app),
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
