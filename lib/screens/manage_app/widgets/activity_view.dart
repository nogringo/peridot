import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/manage_app/manage_app_controller.dart';
import 'package:peridot/screens/manage_app/widgets/request_list.dart';
import 'package:peridot/widgets/border_area_view.dart';
import 'package:peridot/widgets/page_section.dart';

/// The answered requests of the app.
class ActivityView extends StatelessWidget {
  final ManageAppController controller;

  const ActivityView({super.key, required this.controller});

  Future<void> _confirmDelete(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteActivityTitle),
        content: Text(l10n.deleteActivityMessage(controller.activityCount)),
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
    if (confirmed == true) await controller.deleteActivity();
  }

  @override
  Widget build(BuildContext context) {
    if (!controller.hasActivity) return SizedBox.shrink();

    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final filter = controller.activityFilter;
    return PageSection(
      title: l10n.activity,
      action: IconButton(
        tooltip: l10n.deleteAll,
        onPressed: controller.activityCount == 0
            ? null
            : () => _confirmDelete(context),
        icon: Icon(Icons.delete_sweep_outlined),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<ActivityFilter>(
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
            selected: {filter},
            onSelectionChanged: (selection) =>
                controller.filterActivity(selection.single),
            showSelectedIcon: false,
            expandedInsets: EdgeInsets.zero,
          ),
          SizedBox(height: 12),
          if (controller.activity.isEmpty)
            BorderAreaView(
              padding: const EdgeInsets.all(16),
              child: Text(
                l10n.noRequests,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else
            RequestList(
              controller: controller,
              requests: controller.activity,
              showsStatus: filter == ActivityFilter.all,
              onShowMore: controller.hasMoreActivity
                  ? controller.showMoreActivity
                  : null,
            ),
        ],
      ),
    );
  }
}
