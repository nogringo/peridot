import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:dostr_nip19/dostr_nip19.dart';
import 'package:peridot/widgets/profile.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/home/home_controller.dart';
import 'package:peridot/screens/home/home_shell.dart';
import 'package:peridot/screens/home/widgets/app_context_menu.dart';
import 'package:peridot/widgets/responsive_list_view.dart';
import 'package:peridot/screens/home/widgets/no_apps_view.dart';

class ApplicationsView extends StatelessWidget {
  final HomeController controller;

  const ApplicationsView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return ListenableBuilder(
      listenable: Repository.to,
      builder: (context, _) {
        if (Repository.bunker.apps.isEmpty) return NoAppsView();

        return ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final c = controller;
            return Column(
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: homeTabMaxWidth),
                    child: _buildHeader(context, c, l10n),
                  ),
                ),
                Divider(height: 1),
                Expanded(
                  child: c.appsWithRequests.isEmpty
                      ? NoAppsView()
                      : ResponsiveListView.builder(
                          maxWidth: homeTabMaxWidth,
                          padding: EdgeInsets.only(bottom: kToolbarHeight + 12),
                          itemCount: c.appsWithRequests.length,
                          itemBuilder: (context, index) =>
                              _AppTile(app: c.appsWithRequests[index]),
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildHeader(
    BuildContext context,
    HomeController c,
    AppLocalizations l10n,
  ) {
    final accounts = Repository.to.usersPubkeys.toList();
    final hasMultipleAccounts = accounts.length > 1;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 400;

          if (isNarrow) {
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildSortButton(
                    context: context,
                    label: l10n.sortByName,
                    option: AppSortOption.name,
                    currentOption: c.sortOption,
                    currentOrder: c.sortOrder,
                    onTap: () => c.toggleSort(AppSortOption.name),
                  ),
                  SizedBox(width: 8),
                  _buildSortButton(
                    context: context,
                    label: l10n.sortByLastUsed,
                    option: AppSortOption.lastUsed,
                    currentOption: c.sortOption,
                    currentOrder: c.sortOrder,
                    onTap: () => c.toggleSort(AppSortOption.lastUsed),
                  ),
                  if (hasMultipleAccounts) ...[
                    SizedBox(width: 8),
                    _buildAccountFilter(context, c, l10n),
                  ],
                ],
              ),
            );
          }

          return Row(
            children: [
              _buildSortButton(
                context: context,
                label: l10n.sortByName,
                option: AppSortOption.name,
                currentOption: c.sortOption,
                currentOrder: c.sortOrder,
                onTap: () => c.toggleSort(AppSortOption.name),
              ),
              SizedBox(width: 8),
              _buildSortButton(
                context: context,
                label: l10n.sortByLastUsed,
                option: AppSortOption.lastUsed,
                currentOption: c.sortOption,
                currentOrder: c.sortOrder,
                onTap: () => c.toggleSort(AppSortOption.lastUsed),
              ),
              Spacer(),
              if (hasMultipleAccounts) _buildAccountFilter(context, c, l10n),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSortButton({
    required BuildContext context,
    required String label,
    required AppSortOption option,
    required AppSortOption currentOption,
    required AppSortOrder currentOrder,
    required VoidCallback onTap,
  }) {
    final isSelected = option == currentOption;
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;

    return MergeSemantics(
      child: Semantics(
        selected: isSelected,
        value: isSelected
            ? (currentOrder == AppSortOrder.ascending
                  ? l10n.sortAscending
                  : l10n.sortDescending)
            : null,
        child: TextButton.icon(
          onPressed: onTap,
          style: TextButton.styleFrom(
            foregroundColor: isSelected
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurface,
          ),
          icon: isSelected
              ? Icon(
                  currentOrder == AppSortOrder.ascending
                      ? Icons.arrow_upward
                      : Icons.arrow_downward,
                  size: 18,
                )
              : SizedBox(width: 18),
          label: Text(
            label,
            style: TextStyle(
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
      ),
    );
  }

  /// The value of "All accounts": showMenu gives null when it is dismissed.
  static const _allAccounts = '';

  Widget _buildAccountFilter(
    BuildContext context,
    HomeController c,
    AppLocalizations l10n,
  ) {
    return Builder(
      builder: (buttonContext) => TextButton.icon(
        onPressed: () => _openAccountFilter(buttonContext, c, l10n),
        icon: Icon(Icons.filter_list, size: 20),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              c.filterByAccount == null
                  ? l10n.allAccounts
                  : _shortenPubkey(c.filterByAccount!),
            ),
            Icon(Icons.arrow_drop_down, size: 20),
          ],
        ),
      ),
    );
  }

  /// Opens under the button a popup menu, which, unlike a MenuAnchor menu,
  /// keeps away from the edge of the window.
  Future<void> _openAccountFilter(
    BuildContext buttonContext,
    HomeController c,
    AppLocalizations l10n,
  ) async {
    final button = buttonContext.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(buttonContext).overlay!.context.findRenderObject()!
            as RenderBox;
    final selected = await showMenu<String>(
      context: buttonContext,
      position: RelativeRect.fromRect(
        Rect.fromPoints(
          button.localToGlobal(
            button.size.bottomLeft(Offset.zero),
            ancestor: overlay,
          ),
          button.localToGlobal(
            button.size.bottomRight(Offset.zero),
            ancestor: overlay,
          ),
        ),
        Offset.zero & overlay.size,
      ),
      items: [
        CheckedPopupMenuItem(
          value: _allAccounts,
          checked: c.filterByAccount == null,
          child: Text(l10n.allAccounts),
        ),
        PopupMenuDivider(),
        for (final pubkey in Repository.to.usersPubkeys)
          CheckedPopupMenuItem(
            value: pubkey,
            checked: c.filterByAccount == pubkey,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ProfilePicture(pubkey: pubkey, radius: 12),
                SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '${Npub(pubkey).encode().substring(0, 16)}...',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    if (selected == null) return;
    c.setFilterByAccount(selected == _allAccounts ? null : selected);
  }

  String _shortenPubkey(String pubkey) {
    final npub = Npub(pubkey).encode();
    return '${npub.substring(0, 12)}...';
  }
}

const _grayscale = ColorFilter.matrix([
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0, 0, 0, 1, 0, //
]);

class _AppTile extends StatelessWidget {
  final AppWithRequests app;

  const _AppTile({required this.app});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isDisabled = !app.app.isEnabled;
    final picture = ProfilePicture(pubkey: app.app.userPubkey);

    return AppContextMenu(
      app: app.app,
      child: ListTile(
        leading: isDisabled
            ? ColorFiltered(colorFilter: _grayscale, child: picture)
            : picture,
        title: Text(
          app.app.name ?? l10n.unnamedApp,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: isDisabled
                ? Theme.of(context).colorScheme.onSurfaceVariant
                : null,
          ),
        ),
        subtitle: isDisabled ? Text(l10n.appDisabled) : null,
        trailing: app.pendingCount == 0 && app.blockedCount == 0
            ? null
            : Wrap(
                spacing: 8,
                children: [
                  if (app.pendingCount > 0)
                    Chip(
                      shape: StadiumBorder(),
                      avatar: Icon(Icons.access_time),
                      label: Text(app.pendingCount.toString()),
                    ),
                  if (app.blockedCount > 0)
                    Chip(
                      shape: StadiumBorder(),
                      avatar: Icon(Icons.cancel),
                      label: Text(app.blockedCount.toString()),
                    ),
                ],
              ),
        onTap: () => context.go(AppRoutes.manageApp(app.app.appPubkey)),
      ),
    );
  }
}
