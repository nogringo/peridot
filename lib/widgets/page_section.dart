import 'package:material_ui/material_ui.dart';

/// A titled part of a detail page, such as the tags of an event.
class PageSection extends StatelessWidget {
  final String title;
  final String? description;

  /// Shown at the end of the title, such as a button that clears the section.
  final Widget? action;

  final Widget child;

  const PageSection({
    super.key,
    required this.title,
    this.description,
    this.action,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final description = this.description;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
              ),
              ?action,
            ],
          ),
          if (description != null) ...[
            SizedBox(height: 4),
            Text(
              description,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}
