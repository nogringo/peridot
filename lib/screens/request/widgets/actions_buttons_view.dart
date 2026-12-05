import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/request/request_controller.dart';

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
    final Widget? answers;
    if (c.isRequestProcessed) {
      answers = null;
    } else if (c.isRequestBlocked) {
      answers = _Buttons(
        primary: FilledButton(
          onPressed: () => c.allowOnce(context),
          child: Text(l10n.allow),
        ),
      );
    } else {
      answers = _Buttons(
        secondary: OutlinedButton(
          onPressed: () => c.rejectOnce(context),
          child: Text(l10n.reject),
        ),
        primary: FilledButton(
          onPressed: () => c.allowOnce(context),
          child: Text(l10n.allow),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [?createRule, ?answers],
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
