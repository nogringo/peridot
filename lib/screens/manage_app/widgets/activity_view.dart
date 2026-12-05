import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/manage_app/manage_app_controller.dart';
import 'package:peridot/screens/manage_app/widgets/request_list.dart';
import 'package:peridot/widgets/page_section.dart';

/// The newest answered requests of the app, with a link to all of them.
class ActivityView extends StatelessWidget {
  final ManageAppController controller;

  const ActivityView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    if (!controller.hasActivity) return SizedBox.shrink();

    final l10n = AppLocalizations.of(context)!;
    return PageSection(
      title: l10n.activity,
      action: TextButton(
        onPressed: () =>
            context.go(AppRoutes.appActivity(controller.appPubkey)),
        child: Text(l10n.seeAll),
      ),
      child: RequestList(
        controller: controller,
        requests: controller.recentActivity,
        showsStatus: true,
      ),
    );
  }
}
