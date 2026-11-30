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

    return MenuAnchor(
      controller: menuController,
      menuChildren: [
        MenuItemButton(
          leadingIcon: Icon(Icons.edit_outlined),
          onPressed: () => AppActions.rename(context, app),
          child: Text(l10n.rename),
        ),
        // CheckboxMenuButton fits its checkbox in 18px, so its label would not line up with the 24px icons.
        MenuItemButton(
          leadingIcon: SizedBox.square(
            dimension: 24,
            child: ExcludeFocus(
              child: IgnorePointer(
                child: Checkbox(value: app.isEnabled, onChanged: (_) {}),
              ),
            ),
          ),
          onPressed: () => AppActions.setEnabled(app, !app.isEnabled),
          child: Text(l10n.enableThisApp),
        ),
        Divider(),
        MenuItemButton(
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
