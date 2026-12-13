import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/widgets/app_avatar.dart';
import 'package:peridot/widgets/request_date.dart';
import 'package:peridot/widgets/request_label.dart';
import 'package:peridot/widgets/request_menu.dart';
import 'package:peridot/widgets/status_chip.dart';

/// A request in a list of the home page, under the header of its day.
class RequestTile extends StatelessWidget {
  final BunkerRequest request;
  final App app;
  final bool showsStatus;
  final VoidCallback onTap;

  const RequestTile({
    super.key,
    required this.request,
    required this.app,
    this.showsStatus = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return RequestContextMenu(
      request: request,
      child: ListTile(
        leading: AppAvatar(app: app),
        title: Row(
          spacing: 8,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Text(
                app.name ?? l10n.unnamedApp,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            RequestTime(date: request.date),
          ],
        ),
        subtitle: ExpiryBuilder.single(
          request: request,
          builder: (context, expired) => Row(
            spacing: 8,
            children: [
              Expanded(
                child: RequestLabel(
                  request: request.originalRequest,
                  userPubkey: app.userPubkey,
                ),
              ),
              if (showsStatus || expired)
                StatusIcon(status: request.status, expired: expired),
            ],
          ),
        ),
        onTap: onTap,
      ),
    );
  }
}
