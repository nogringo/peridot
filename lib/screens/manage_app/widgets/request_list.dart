import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/screens/manage_app/manage_app_controller.dart';
import 'package:peridot/utils/translate_permission.dart';
import 'package:peridot/widgets/border_area_view.dart';
import 'package:peridot/widgets/status_chip.dart';

/// Requests of the app, each opening its request page.
class RequestList extends StatelessWidget {
  final ManageAppController controller;
  final List<BunkerRequest> requests;
  final bool showsStatus;

  /// Shows the next page, or null when every request is shown.
  final VoidCallback? onShowMore;

  const RequestList({
    super.key,
    required this.controller,
    required this.requests,
    this.showsStatus = false,
    this.onShowMore,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final dateFormat = DateFormat.yMMMMd(l10n.localeName).add_Hms();
    final onShowMore = this.onShowMore;
    return BorderAreaView(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final request in requests)
            ListTile(
              shape: borderAreaTileShape,
              title: Text(
                translatePermission(
                  context,
                  request.originalRequest.commandString,
                ),
              ),
              subtitle: Text(dateFormat.format(request.date)),
              trailing: showsStatus ? StatusChip(status: request.status) : null,
              onTap: () =>
                  controller.openReqScreen(context, request.originalRequest),
            ),
          if (onShowMore != null)
            Padding(
              // Lines the label up with the titles of the tiles.
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: onShowMore,
                  child: Text(l10n.showMore),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
