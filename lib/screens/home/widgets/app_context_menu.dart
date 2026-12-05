import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/widgets/app_menu.dart';
import 'package:peridot/widgets/context_menu.dart';

/// Opens the quick actions of [app] on a right click or a long press.
class AppContextMenu extends StatelessWidget {
  final App app;
  final Widget child;

  const AppContextMenu({super.key, required this.app, required this.child});

  @override
  Widget build(BuildContext context) {
    return ContextMenuRegion(
      onOpen: (position) => showAppMenu(context, app, position),
      child: child,
    );
  }
}
