import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/widgets/empty_state_view.dart';

class NoRequestsView extends StatelessWidget {
  const NoRequestsView({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return EmptyStateView(
      icon: Icons.inbox_outlined,
      title: l10n.noRequests,
      message: l10n.whenYouReceiveRequests,
    );
  }
}
