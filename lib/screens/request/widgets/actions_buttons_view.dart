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

    if (c.isRequestBlocked) {
      return _Buttons(
        primary: FilledButton(
          onPressed: () => c.allowOnce(context),
          child: Text(l10n.allow),
        ),
      );
    }

    return _Buttons(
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
