import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/widgets/context_menu.dart';

enum _RequestMenuAction { reject, delete }

/// Opens the quick action of [request] on a right click or a long press:
/// reject it while it waits, delete it once answered.
class RequestContextMenu extends StatelessWidget {
  final BunkerRequest request;
  final Widget child;

  const RequestContextMenu({
    super.key,
    required this.request,
    required this.child,
  });

  Future<void> _open(BuildContext context, Offset position) async {
    final l10n = AppLocalizations.of(context)!;
    final repository = Repository.of(context);
    final original = request.originalRequest;
    // No "Allow": the request page shows what the app asks before it is signed.
    final action = await showMenuAt(context, position, [
      if (request.status == BunkerRequestStatus.pending)
        iconMenuItem(_RequestMenuAction.reject, Icons.block, l10n.reject)
      else
        iconMenuItem(
          _RequestMenuAction.delete,
          Icons.delete_outline,
          l10n.delete,
          color: Theme.of(context).colorScheme.error,
        ),
    ]);
    switch (action) {
      case _RequestMenuAction.reject:
        await repository.bunker.rejectRequest(
          original,
          decision: RequestDecision.user,
        );
      case _RequestMenuAction.delete:
        await repository.requestLog.delete([request.key]);
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ContextMenuRegion(
      onOpen: (position) => _open(context, position),
      child: child,
    );
  }
}
