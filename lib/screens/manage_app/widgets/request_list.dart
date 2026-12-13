import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/screens/manage_app/manage_app_controller.dart';
import 'package:peridot/widgets/border_area_view.dart';
import 'package:peridot/widgets/request_date.dart';
import 'package:peridot/widgets/request_label.dart';
import 'package:peridot/widgets/request_menu.dart';
import 'package:peridot/widgets/status_chip.dart';

/// Requests of the app by day, each opening its request page.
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
    final onShowMore = this.onShowMore;
    return BorderAreaView(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final entry in withDays(requests))
            if (entry case DateTime day)
              DayHeader(day: day)
            else if (entry case BunkerRequest request)
              AppRequestTile(
                request: request,
                showsStatus: showsStatus,
                shape: borderAreaTileShape,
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

/// A request in a list of its app, under the header of its day.
class AppRequestTile extends StatelessWidget {
  final BunkerRequest request;
  final bool showsStatus;
  final ShapeBorder? shape;
  final VoidCallback onTap;

  const AppRequestTile({
    super.key,
    required this.request,
    this.showsStatus = false,
    this.shape,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final app = Repository.of(context).bunker.getApp(request.originalRequest);
    return RequestContextMenu(
      request: request,
      child: ListTile(
        shape: shape,
        title: Row(
          spacing: 8,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: RequestLabel(
                request: request.originalRequest,
                userPubkey: app?.userPubkey,
              ),
            ),
            // Centers the icon on the time, unlike the baseline row.
            ExpiryBuilder.single(
              request: request,
              builder: (context, expired) => Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  RequestTime(date: request.date),
                  if (showsStatus || expired)
                    StatusIcon(status: request.status, expired: expired),
                ],
              ),
            ),
          ],
        ),
        onTap: onTap,
      ),
    );
  }
}
