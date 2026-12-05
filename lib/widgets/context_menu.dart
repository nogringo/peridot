import 'package:material_ui/material_ui.dart';

// Popup menus, not MenuAnchor: a MenuAnchor menu that overflows the window
// sticks to its edge, while a popup menu keeps 8 away from it.

/// Opens [items] at [globalPosition], such as where the user right-clicked.
Future<T?> showMenuAt<T>(
  BuildContext context,
  Offset globalPosition,
  List<PopupMenuEntry<T>> items,
) {
  final overlay =
      Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
  final position = overlay.globalToLocal(globalPosition);
  return showMenu<T>(
    context: context,
    position: RelativeRect.fromRect(
      position & Size.zero,
      Offset.zero & overlay.size,
    ),
    items: items,
  );
}

PopupMenuItem<T> iconMenuItem<T>(
  T value,
  IconData icon,
  String label, {
  Color? color,
}) => PopupMenuItem(
  value: value,
  child: Row(
    children: [
      Icon(icon, size: 20, color: color),
      SizedBox(width: 8),
      Text(label, style: TextStyle(color: color)),
    ],
  ),
);

/// Calls [onOpen] where [child] is right-clicked or long-pressed.
class ContextMenuRegion extends StatelessWidget {
  final void Function(Offset globalPosition) onOpen;
  final Widget child;

  const ContextMenuRegion({
    super.key,
    required this.onOpen,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    // A gesture detector alone adds a node without the label of the child.
    return MergeSemantics(
      child: Semantics(
        onLongPress: () {
          final box = context.findRenderObject()! as RenderBox;
          onOpen(box.localToGlobal(box.size.center(Offset.zero)));
        },
        child: GestureDetector(
          excludeFromSemantics: true,
          onSecondaryTapUp: (details) => onOpen(details.globalPosition),
          onLongPressStart: (details) => onOpen(details.globalPosition),
          child: child,
        ),
      ),
    );
  }
}
