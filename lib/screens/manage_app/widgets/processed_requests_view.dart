import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/screens/manage_app/manage_app_controller.dart';
import 'package:peridot/widgets/border_area_view.dart';
import 'package:peridot/utils/translate_permission.dart';

class ProcessedRequestsView extends StatelessWidget {
  final ManageAppController controller;

  const ProcessedRequestsView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    const status = BunkerRequestStatus.processed;
    final requests = controller.requestsWith(status);

    if (requests.isEmpty) return Container();

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: BorderAreaView(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isNarrow = constraints.maxWidth < 300;
                  if (isNarrow) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.processedRequestsCount(
                            controller.countOf(status),
                          ),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        if (requests.isNotEmpty)
                          TextButton.icon(
                            onPressed: () async {
                              await controller.deleteAllRequests(status);
                            },
                            icon: Icon(Icons.delete_sweep),
                            label: Text(l10n.deleteAll),
                          ),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.processedRequestsCount(
                            controller.countOf(status),
                          ),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      if (requests.isNotEmpty)
                        TextButton.icon(
                          onPressed: () async {
                            await controller.deleteAllRequests(status);
                          },
                          icon: Icon(Icons.delete_sweep),
                          label: Text(l10n.deleteAll),
                        ),
                    ],
                  );
                },
              ),
            ),
            ...requests.map((req) {
              return ListTile(
                title: Text(
                  translatePermission(
                    context,
                    req.originalRequest.commandString,
                  ),
                ),
                subtitle: Text(
                  DateFormat.yMMMMd(l10n.localeName).add_Hms().format(req.date),
                ),
                trailing: IconButton(
                  tooltip: l10n.delete,
                  onPressed: () async {
                    await controller.deleteRequest(req.originalRequest.id);
                  },
                  icon: Icon(Icons.delete_outlined),
                ),
                onTap: () =>
                    controller.openReqScreen(context, req.originalRequest),
              );
            }),
            if (controller.hasMore(status))
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: () => controller.showMore(status),
                    child: Text(l10n.showMore),
                  ),
                ),
              ),
            SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}
