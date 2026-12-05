import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/manage_app/manage_app_controller.dart';
import 'package:peridot/screens/manage_app/widgets/request_list.dart';
import 'package:peridot/widgets/page_section.dart';

class PendingRequestsView extends StatelessWidget {
  final ManageAppController controller;

  const PendingRequestsView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    if (controller.pendingRequests.isEmpty) return SizedBox.shrink();

    final l10n = AppLocalizations.of(context)!;
    return PageSection(
      title: l10n.pendingRequestsCount(controller.pendingCount),
      child: RequestList(
        controller: controller,
        requests: controller.pendingRequests,
        onShowMore: controller.hasMorePending
            ? controller.showMorePending
            : null,
      ),
    );
  }
}
