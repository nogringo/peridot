import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';

/// A permission that a new app asks for, and what Peridot does with the
/// requests it covers.
class PermissionTile extends StatelessWidget {
  final String title;
  final String? subtitle;

  /// Shows [subtitle] as a warning.
  final bool isRisky;

  final RuleAction action;
  final ValueChanged<RuleAction> onChanged;

  const PermissionTile({
    super.key,
    required this.title,
    this.subtitle,
    this.isRisky = false,
    required this.action,
    required this.onChanged,
  });

  // Narrower, the text beside the picker would wrap after a word or two.
  static const _stackedWidth = 400.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final subtitle = this.subtitle;
    final label = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        if (isRisky)
          Icon(Icons.warning_amber_rounded, color: colorScheme.error),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.bodyLarge),
              if (subtitle != null)
                Text(
                  subtitle,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: isRisky
                        ? colorScheme.error
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    final picker = _ActionPicker(action: action, onChanged: onChanged);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth < _stackedWidth
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [label, picker],
              )
            : Row(
                spacing: 16,
                children: [
                  Expanded(child: label),
                  picker,
                ],
              ),
      ),
    );
  }
}

/// The selected action takes the color of its status in the rules of an app.
class _ActionPicker extends StatelessWidget {
  final RuleAction action;
  final ValueChanged<RuleAction> onChanged;

  const _ActionPicker({required this.action, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final (background, foreground) = switch (action) {
      RuleAction.allow => (
        colorScheme.primaryContainer,
        colorScheme.onPrimaryContainer,
      ),
      RuleAction.ask => (
        colorScheme.tertiaryContainer,
        colorScheme.onTertiaryContainer,
      ),
      RuleAction.reject => (
        colorScheme.errorContainer,
        colorScheme.onErrorContainer,
      ),
    };
    return SegmentedButton<RuleAction>(
      segments: [
        ButtonSegment(
          value: RuleAction.allow,
          icon: Icon(Icons.check),
          tooltip: l10n.allow,
        ),
        ButtonSegment(
          value: RuleAction.ask,
          icon: Icon(Icons.access_time),
          tooltip: l10n.ruleAsk,
        ),
        ButtonSegment(
          value: RuleAction.reject,
          icon: Icon(Icons.block),
          tooltip: l10n.reject,
        ),
      ],
      selected: {action},
      showSelectedIcon: false,
      onSelectionChanged: (selected) => onChanged(selected.single),
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: background,
        selectedForegroundColor: foreground,
      ),
    );
  }
}
