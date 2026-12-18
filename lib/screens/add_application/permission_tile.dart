import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/utils/describe_rule.dart';

const _horizontalPadding = 16.0;

const _pickerSpacing = 16.0;

// Narrower, the text beside the picker would wrap after a word or two.
const _minTextWidth = 216.0;

const _minButtonWidth = 56.0;

const _pickerActions = [RuleAction.allow, RuleAction.ask, RuleAction.reject];

TextStyle? _actionNameStyle(ThemeData theme) => theme.textTheme.labelMedium
    ?.copyWith(color: theme.colorScheme.onSurfaceVariant);

/// Wide enough for a [PermissionActionsHeader] to name each button above it.
double _pickerWidth(BuildContext context) {
  final l10n = AppLocalizations.of(context)!;
  final painter = TextPainter(
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  );
  var widestName = 0.0;
  for (final action in _pickerActions) {
    painter
      ..text = TextSpan(
        text: actionLabel(l10n, action),
        style: _actionNameStyle(Theme.of(context)),
      )
      ..layout();
    widestName = max(widestName, painter.width);
  }
  painter.dispose();
  return _pickerActions.length * max(_minButtonWidth, widestName + 8);
}

/// Whether a tile [width] wide has its picker under its text, not beside it.
bool _isStacked(BuildContext context, double width) =>
    width - _pickerSpacing - _pickerWidth(context) < _minTextWidth;

/// The names of the buttons of the pickers of the [PermissionTile]s under it,
/// each above its button. Empty where the pickers are under their text: there
/// the buttons show their names.
class PermissionActionsHeader extends StatelessWidget {
  const PermissionActionsHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final style = _actionNameStyle(Theme.of(context));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _horizontalPadding),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (_isStacked(context, constraints.maxWidth)) return SizedBox();
          return Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              // Each button already says its name.
              child: ExcludeSemantics(
                child: SizedBox(
                  width: _pickerWidth(context),
                  child: Row(
                    children: [
                      for (final action in _pickerActions)
                        Expanded(
                          child: Text(
                            actionLabel(l10n, action),
                            style: style,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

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
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: _horizontalPadding,
        vertical: 12,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) =>
            _isStacked(context, constraints.maxWidth)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  label,
                  _ActionPicker(
                    action: action,
                    onChanged: onChanged,
                    isNamed: true,
                  ),
                ],
              )
            : Row(
                spacing: _pickerSpacing,
                children: [
                  Expanded(child: label),
                  SizedBox(
                    width: _pickerWidth(context),
                    child: _ActionPicker(action: action, onChanged: onChanged),
                  ),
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

  /// Whether the buttons show their names, not the icons that a
  /// [PermissionActionsHeader] names.
  final bool isNamed;

  const _ActionPicker({
    required this.action,
    required this.onChanged,
    this.isNamed = false,
  });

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
        for (final action in _pickerActions)
          if (isNamed)
            ButtonSegment(
              value: action,
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(actionLabel(l10n, action)),
              ),
            )
          else
            ButtonSegment(
              value: action,
              icon: Icon(switch (action) {
                RuleAction.allow => Icons.check,
                RuleAction.ask => Icons.access_time,
                RuleAction.reject => Icons.block,
              }),
              tooltip: actionLabel(l10n, action),
            ),
      ],
      selected: {action},
      showSelectedIcon: false,
      onSelectionChanged: (selected) => onChanged(selected.single),
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: background,
        selectedForegroundColor: foreground,
        // Leaves a long name the width of its button on a narrow phone.
        padding: isNamed ? EdgeInsets.symmetric(horizontal: 4) : null,
      ),
    );
  }
}
