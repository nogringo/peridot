import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/home/home_controller.dart';
import 'package:peridot/screens/home/widgets/requests_icon_view.dart';
import 'package:peridot/screens/home/widgets/settings_icon_view.dart';
import 'package:peridot/screens/home/widgets/waiting_requests_banner.dart';
import 'package:peridot/widgets/brand_logo.dart';
import 'package:peridot/widgets/request_date.dart';
import 'package:peridot/controllers/repository.dart';

enum HomeTab { applications, requests, logs }

bool isWideLayout(BuildContext context) =>
    MediaQuery.sizeOf(context).width > 600;

const homeTabMaxWidth = 800.0;

class HomeScope extends InheritedWidget {
  final HomeController controller;
  final StatefulNavigationShell navigationShell;
  final int lastTabIndex;

  const HomeScope({
    super.key,
    required this.controller,
    required this.navigationShell,
    required this.lastTabIndex,
    required super.child,
  });

  // Read at use time, so pages do not rebuild on every navigation.
  static HomeScope of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<HomeScope>()!;

  void showLastTab() => navigationShell.goBranch(lastTabIndex);

  @override
  bool updateShouldNotify(HomeScope oldWidget) => false;
}

class HomeShell extends StatefulWidget {
  final GoRouterState state;
  final StatefulNavigationShell navigationShell;

  const HomeShell({
    super.key,
    required this.state,
    required this.navigationShell,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late final controller = HomeController(Repository.of(context))..init();
  var lastTabIndex = 0;

  StatefulNavigationShell get navigationShell => widget.navigationShell;

  int? get selectedTabIndex =>
      navigationShell.currentIndex < HomeTab.values.length
      ? navigationShell.currentIndex
      : null;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void selectTab(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    lastTabIndex = selectedTabIndex ?? lastTabIndex;
    return HomeScope(
      controller: controller,
      navigationShell: navigationShell,
      lastTabIndex: lastTabIndex,
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => ExpiryBuilder(
          requests: controller.pendingRequests,
          builder: (context, expired) {
            final waiting = [
              for (final request in controller.pendingRequests)
                if (!expired.contains(request)) request,
            ];
            final banner =
                waiting.isEmpty ||
                    AppRoutes.showsPendingRequests(widget.state.uri)
                ? null
                : WaitingRequestsBanner(requests: waiting);
            return isWideLayout(context)
                ? _buildLargeLayout(context, banner)
                : _buildSmallLayout(context, banner);
          },
        ),
      ),
    );
  }

  Widget _buildSmallLayout(BuildContext context, Widget? banner) {
    final l10n = AppLocalizations.of(context)!;
    final isAtTabRoot = AppRoutes.tabs.contains(widget.state.uri.path);
    final navigationBar = isAtTabRoot
        ? NavigationBar(
            selectedIndex: navigationShell.currentIndex,
            destinations: [
              NavigationDestination(
                icon: Icon(Icons.apps),
                label: l10n.applications,
              ),
              NavigationDestination(
                icon: RequestsIconView(controller: controller),
                label: l10n.requests,
              ),
              NavigationDestination(
                icon: Icon(Icons.history),
                label: l10n.logs,
              ),
            ],
            onDestinationSelected: selectTab,
          )
        : null;
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: banner == null
          ? navigationBar
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SafeArea(
                  top: false,
                  bottom: navigationBar == null,
                  child: banner,
                ),
                ?navigationBar,
              ],
            ),
    );
  }

  Widget _buildLargeLayout(BuildContext context, Widget? banner) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isExtraWide = constraints.maxWidth >= 1000;
          return Row(
            children: [
              NavigationRail(
                extended: isExtraWide,
                leading: Builder(
                  builder: (context) {
                    const icon = BrandLogo();
                    void addApp() => context.go(AppRoutes.addApplication);

                    if (isExtraWide) {
                      return SizedBox(
                        width: 256,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(width: 12),
                                  icon,
                                  SizedBox(width: 24),
                                  Text(
                                    l10n.appBrandName,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge,
                                  ),
                                ],
                              ),
                              SizedBox(height: 16),
                              FloatingActionButton.extended(
                                elevation: 0,
                                onPressed: addApp,
                                icon: Icon(Icons.add),
                                label: Text(l10n.addAnApp),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    return Column(
                      children: [
                        icon,
                        SizedBox(height: 16),
                        FloatingActionButton(
                          elevation: 0,
                          tooltip: l10n.addAnApp,
                          onPressed: addApp,
                          child: Icon(Icons.add),
                        ),
                      ],
                    );
                  },
                ),
                destinations: [
                  NavigationRailDestination(
                    icon: Icon(Icons.apps),
                    label: Text(l10n.applications),
                  ),
                  NavigationRailDestination(
                    icon: RequestsIconView(controller: controller),
                    label: Text(l10n.requests),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.history),
                    label: Text(l10n.logs),
                  ),
                ],
                trailing: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Builder(
                    builder: (context) {
                      if (isExtraWide) {
                        return SizedBox(
                          width: 256,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: OutlinedButton.icon(
                              onPressed: () => context.go(AppRoutes.settings),
                              label: Text(l10n.settings),
                              icon: SettingsIconView(),
                            ),
                          ),
                        );
                      }
                      return IconButton(
                        tooltip: l10n.settings,
                        onPressed: () => context.go(AppRoutes.settings),
                        icon: SettingsIconView(),
                      );
                    },
                  ),
                ),
                trailingAtBottom: true,
                selectedIndex: selectedTabIndex,
                onDestinationSelected: selectTab,
              ),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: Theme.of(context).dividerColor,
                        width: 1.5,
                      ),
                    ),
                  ),
                  child: Column(
                    children: [
                      Expanded(child: navigationShell),
                      ?banner,
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
