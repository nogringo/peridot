import 'package:material_ui/material_ui.dart';
import 'package:peridot/widgets/border_area_view.dart';

/// A [BorderAreaView] whose [child] only shows once its [title] is tapped.
class FoldedArea extends StatefulWidget {
  final String title;

  /// Shown before the fold icon, such as a copy button.
  final List<Widget> actions;

  final Widget child;

  const FoldedArea({
    super.key,
    required this.title,
    this.actions = const [],
    required this.child,
  });

  @override
  State<FoldedArea> createState() => _FoldedAreaState();
}

class _FoldedAreaState extends State<FoldedArea> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    return BorderAreaView(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: _isExpanded,
            child: ListTile(
              shape: borderAreaTileShape,
              title: Text(widget.title),
              onTap: () => setState(() => _isExpanded = !_isExpanded),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ...widget.actions,
                  AnimatedRotation(
                    turns: _isExpanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(Icons.expand_more),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: _isExpanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: widget.child,
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}
