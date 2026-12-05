import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/home/home_controller.dart';
import 'package:peridot/screens/home/home_shell.dart';
import 'package:peridot/screens/home/widgets/request_tile.dart';
import 'package:peridot/widgets/request_date.dart';
import 'package:peridot/widgets/responsive_list_view.dart';

class LogsView extends StatelessWidget {
  final HomeController controller;

  const LogsView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return ListenableBuilder(
      listenable: Repository.to,
      builder: (context, _) {
        return ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final c = controller;
            if (!c.hasLogs) {
              return Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.history,
                      size: 64,
                      color: Theme.of(context).colorScheme.outline,
                    ),
                    SizedBox(height: 16),
                    Text(
                      l10n.noLogs,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
              );
            }

            final entries = withDays(c.logs);
            final list = ResponsiveListView.builder(
              maxWidth: homeTabMaxWidth,
              itemCount: entries.length + (c.hasMoreLogs ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == entries.length) {
                  return _NextPageLoader(controller: c);
                }
                return switch (entries[index]) {
                  DateTime day => DayHeader(day: day),
                  BunkerRequest req => _buildTile(context, req),
                  _ => null,
                };
              },
            );
            // On narrow screens the button lives in the app bar.
            if (!isWideLayout(context)) return list;

            return Column(
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: homeTabMaxWidth),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: DeleteLogsButton(controller: c),
                      ),
                    ),
                  ),
                ),
                Divider(height: 1),
                Expanded(child: list),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildTile(BuildContext context, BunkerRequest req) {
    final app = Repository.bunker.getApp(req.originalRequest);
    if (app == null) return SizedBox.shrink();
    return RequestTile(
      request: req,
      app: app,
      showsStatus: true,
      onTap: () => context.go(AppRoutes.loggedRequest(req.originalRequest.id)),
    );
  }
}

/// Deletes every log once the user confirms, and hides while there is none.
class DeleteLogsButton extends StatelessWidget {
  final HomeController controller;

  const DeleteLogsButton({super.key, required this.controller});

  Future<void> _confirmDelete(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteAllLogs),
        content: Text(l10n.deleteAllLogsConfirm),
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
    if (confirmed == true) await controller.deleteAllLogs();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (!controller.hasLogs) return SizedBox.shrink();
        return IconButton(
          tooltip: AppLocalizations.of(context)!.deleteAll,
          onPressed: () => _confirmDelete(context),
          icon: Icon(Icons.delete_sweep_outlined),
        );
      },
    );
  }
}

/// Reads the next page of logs while the list shows it.
class _NextPageLoader extends StatelessWidget {
  final HomeController controller;

  const _NextPageLoader({required this.controller});

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => controller.loadMoreLogs(),
    );
    return const Padding(
      padding: EdgeInsets.all(16),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}
