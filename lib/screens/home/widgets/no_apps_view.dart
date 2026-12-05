import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/widgets/empty_state_view.dart';

class NoAppsView extends StatelessWidget {
  const NoAppsView({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return EmptyStateView(
      icon: Icons.apps_outlined,
      title: l10n.noApplicationsConnected,
      message: l10n.connectAnAppHint,
      action: FilledButton.tonalIcon(
        onPressed: () => context.go(AppRoutes.addApplication),
        icon: Icon(Icons.add),
        label: Text(l10n.addAnApp),
      ),
    );
  }
}
