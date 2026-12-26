import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/screens/home/home_shell.dart';
import 'package:peridot/services/request_window.dart';
import 'package:peridot/widgets/app_avatar.dart';
import 'package:peridot/widgets/request_label.dart';

/// Tells the user of [requests] that wait for their answer, while they are on
/// a page that does not show them.
class WaitingRequestsBanner extends StatelessWidget {
  final List<BunkerRequest> requests;

  const WaitingRequestsBanner({super.key, required this.requests});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final request = requests.length == 1 ? requests.single : null;
    final app = request == null
        ? null
        : Repository.of(context).bunker.appWithId(request.appId);
    return Material(
      color: colorScheme.secondaryContainer,
      child: Semantics(
        container: true,
        liveRegion: true,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: homeTabMaxWidth),
            child: ListTile(
              textColor: colorScheme.onSecondaryContainer,
              iconColor: colorScheme.onSecondaryContainer,
              leading: app == null
                  ? const Icon(Icons.inbox)
                  : AppAvatar(key: ValueKey(app.id), app: app),
              title: Text(
                app == null
                    ? l10n.pendingRequestsCount(requests.length)
                    : l10n.appWaitsForAnswer(app.name ?? l10n.unnamedApp),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: app == null
                  ? null
                  : RequestLabel(
                      request: request!.originalRequest,
                      userPubkey: app.userPubkey,
                    ),
              trailing: FilledButton(
                onPressed: () => RequestWindow.to.open(requests),
                child: Text(l10n.viewRequests),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
