import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/screens/manage_app/app_activity_controller.dart';
import 'package:peridot/screens/manage_app/widgets/request_list.dart';
import 'package:peridot/widgets/next_page_loader.dart';
import 'package:peridot/widgets/not_found_page.dart';
import 'package:peridot/widgets/request_date.dart';
import 'package:peridot/widgets/responsive_list_view.dart';

const _maxWidth = 600.0;

/// Every answered request of an app, by day.
class AppActivityPage extends StatefulWidget {
  final String appPubkey;

  const AppActivityPage({super.key, required this.appPubkey});

  @override
  State<AppActivityPage> createState() => _AppActivityPageState();
}

class _AppActivityPageState extends State<AppActivityPage> {
  late final AppActivityController controller;
  late final Listenable listenable;

  @override
  void initState() {
    super.initState();
    controller = AppActivityController(widget.appPubkey);
    listenable = Listenable.merge([controller, Repository.to]);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteActivityTitle),
        content: Text(l10n.deleteActivityMessage(controller.count)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed == true) await controller.deleteFiltered();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final l10n = AppLocalizations.of(context)!;
        final hasApp = Repository.bunker.apps.any(
          (app) => app.appPubkey == widget.appPubkey,
        );
        if (!hasApp) {
          return NotFoundPage(
            title: l10n.appNotFound,
            message: l10n.appNotFoundMessage,
          );
        }
        final c = controller;
        return Scaffold(
          appBar: AppBar(
            title: Text(l10n.activity),
            actions: [
              if (c.hasActivity)
                IconButton(
                  tooltip: l10n.deleteAll,
                  onPressed: c.count == 0
                      ? null
                      : () => _confirmDelete(context),
                  icon: Icon(Icons.delete_sweep_outlined),
                ),
              SizedBox(width: 8),
            ],
            bottom: c.hasActivity ? _FilterBar(controller: c) : null,
          ),
          body: _buildList(context),
        );
      },
    );
  }

  Widget _buildList(BuildContext context) {
    final c = controller;
    if (!c.isLoaded) return SizedBox.shrink();
    if (c.requests.isEmpty) {
      final theme = Theme.of(context);
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            Icon(Icons.history, size: 64, color: theme.colorScheme.outline),
            Text(
              AppLocalizations.of(context)!.noRequests,
              style: theme.textTheme.titleMedium,
            ),
          ],
        ),
      );
    }

    final entries = withDays(c.requests);
    return ResponsiveListView.builder(
      maxWidth: _maxWidth,
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: entries.length + (c.hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == entries.length) return NextPageLoader(onShown: c.loadMore);
        return switch (entries[index]) {
          DateTime day => DayHeader(day: day),
          BunkerRequest request => AppRequestTile(
            request: request,
            showsStatus: c.filter == ActivityFilter.all,
            onTap: () => c.openRequest(context, request),
          ),
          _ => null,
        };
      },
    );
  }
}

/// Stays under the title while the list scrolls.
class _FilterBar extends StatelessWidget implements PreferredSizeWidget {
  final AppActivityController controller;

  const _FilterBar({required this.controller});

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // The app bar lays its bottom out at its own height, not at preferredSize.
    return SizedBox(
      height: preferredSize.height,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxWidth),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<ActivityFilter>(
              segments: [
                ButtonSegment(
                  value: ActivityFilter.all,
                  label: Text(l10n.activityAll),
                ),
                ButtonSegment(
                  value: ActivityFilter.allowed,
                  label: Text(l10n.allowed),
                ),
                ButtonSegment(
                  value: ActivityFilter.blocked,
                  label: Text(l10n.blocked),
                ),
              ],
              selected: {controller.filter},
              onSelectionChanged: (selection) =>
                  controller.filterBy(selection.single),
              showSelectedIcon: false,
              expandedInsets: EdgeInsets.zero,
            ),
          ),
        ),
      ),
    );
  }
}
