import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/request/request_controller.dart';
import 'package:peridot/services/request_window.dart';

class ActionsButtonsView extends StatelessWidget {
  final RequestController controller;

  const ActionsButtonsView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final c = controller;

    final createRule = c.canCreateRule
        ? TextButton.icon(
            onPressed: () => c.createRule(context),
            icon: Icon(Icons.rule),
            label: Text(l10n.createRule),
          )
        : null;

    return ValueListenableBuilder(
      valueListenable: RequestWindow.answersLocked,
      builder: (context, isLocked, _) {
        final allow = FilledButton(
          style: c.erases ? _destructive(context) : null,
          onPressed: isLocked ? null : () => _allow(context),
          child: Text(l10n.allow),
        );
        final Widget? answers;
        if (c.isRequestProcessed) {
          answers = null;
        } else if (c.isRequestBlocked) {
          answers = _Buttons(primary: allow);
        } else {
          answers = _Buttons(
            secondary: OutlinedButton(
              onPressed: isLocked ? null : () => c.rejectOnce(context),
              child: Text(l10n.reject),
            ),
            primary: allow,
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [?createRule, ?answers],
        );
      },
    );
  }

  /// A request to vanish asks once more: Allow sits where the user taps it
  /// for every other request.
  Future<void> _allow(BuildContext context) async {
    if (controller.eventKind == 62 && !await _confirmVanish(context)) return;
    if (context.mounted) controller.allowOnce(context);
  }

  static Future<bool> _confirmVanish(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final style = _destructive(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.vanishConfirmTitle),
        content: Text(l10n.vanishWarningMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: style,
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.erase),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  static ButtonStyle _destructive(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return FilledButton.styleFrom(
      backgroundColor: colorScheme.error,
      foregroundColor: colorScheme.onError,
    );
  }
}

/// The confirming action last, as in a dialog.
class _Buttons extends StatelessWidget {
  final Widget? secondary;
  final Widget primary;

  const _Buttons({this.secondary, required this.primary});

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: 8,
      children: [
        if (secondary case final secondary?) Expanded(child: secondary),
        Expanded(child: primary),
      ],
    );
  }
}
