import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/home/destinations/applications_view.dart';
import 'package:peridot/screens/home/destinations/logs_view.dart';
import 'package:peridot/screens/home/destinations/requests_view.dart';
import 'package:peridot/screens/home/home_shell.dart';
import 'package:peridot/screens/home/widgets/settings_icon_view.dart';
import 'package:peridot/widgets/brand_logo.dart';

class HomeTabPage extends StatelessWidget {
  final HomeTab tab;

  const HomeTabPage({super.key, required this.tab});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final controller = HomeScope.of(context).controller;
    return Scaffold(
      // The navigation bar already names the tab.
      appBar: isWideLayout(context)
          ? null
          : AppBar(
              title: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const BrandLogo(size: 28),
                  const SizedBox(width: 12),
                  Text(l10n.appBrandName),
                ],
              ),
              actions: [
                if (tab == HomeTab.logs)
                  DeleteLogsButton(controller: controller),
                IconButton(
                  tooltip: l10n.settings,
                  onPressed: () => context.go(AppRoutes.settings),
                  icon: SettingsIconView(),
                ),
                SizedBox(width: 12),
              ],
            ),
      body: switch (tab) {
        HomeTab.applications => ApplicationsView(controller: controller),
        HomeTab.requests => RequestsView(controller: controller),
        HomeTab.logs => LogsView(controller: controller),
      },
      // On wide screens this button lives in the navigation rail.
      floatingActionButton:
          tab == HomeTab.applications && !isWideLayout(context)
          ? ListenableBuilder(
              listenable: controller.repository,
              builder: (context, _) => controller.repository.bunker.apps.isEmpty
                  ? SizedBox.shrink()
                  : FloatingActionButton(
                      tooltip: l10n.addAnApp,
                      onPressed: () => context.go(AppRoutes.addApplication),
                      child: Icon(Icons.add),
                    ),
            )
          : null,
    );
  }
}
