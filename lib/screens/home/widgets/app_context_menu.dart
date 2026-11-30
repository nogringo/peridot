import 'package:material_ui/material_ui.dart';
import 'package:nostr_bunker/nostr_bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/utils/app_actions.dart';

/// Opens the quick actions of [app] on a right click or a long press.
class AppContextMenu extends StatefulWidget {
  final App app;
  final Widget child;

  const AppContextMenu({super.key, required this.app, required this.child});

  @override
  State<AppContextMenu> createState() => _AppContextMenuState();
}

class _AppContextMenuState extends State<AppContextMenu> {
  final menuController = MenuController();

  void open(Offset position) => menuController.open(position: position);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final app = widget.app;
    final error = Theme.of(context).colorScheme.error;

    return MenuAnchor(
      controller: menuController,
      menuChildren: [
        MenuItemButton(
          leadingIcon: Icon(Icons.edit_outlined),
          onPressed: () => AppActions.rename(context, app),
          child: Text(l10n.rename),
        ),
        MenuItemButton(
          leadingIcon: Icon(
            app.isEnabled ? Icons.block : Icons.check_circle_outline,
          ),
          onPressed: () => AppActions.setEnabled(app, !app.isEnabled),
          child: Text(app.isEnabled ? l10n.disableApp : l10n.enableApp),
        ),
        Divider(),
        MenuItemButton(
          style: MenuItemButton.styleFrom(
            foregroundColor: error,
            iconColor: error,
          ),
          leadingIcon: Icon(Icons.delete_outline),
          onPressed: () => AppActions.delete(context, app),
          child: Text(l10n.delete),
        ),
      ],
      child: GestureDetector(
        onSecondaryTapUp: (details) => open(details.localPosition),
        onLongPressStart: (details) => open(details.localPosition),
        child: widget.child,
      ),
    );
  }
}
