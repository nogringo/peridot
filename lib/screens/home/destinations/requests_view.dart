import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/home/home_controller.dart';
import 'package:peridot/screens/home/home_shell.dart';
import 'package:peridot/screens/home/widgets/request_tile.dart';
import 'package:peridot/widgets/request_date.dart';
import 'package:peridot/widgets/responsive_list_view.dart';
import 'package:peridot/screens/home/widgets/no_requests_view.dart';

class RequestsView extends StatelessWidget {
  final HomeController controller;

  const RequestsView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.repository,
      builder: (context, _) {
        return ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final c = controller;
            if (c.pendingRequests.isEmpty) return NoRequestsView();

            final entries = withDays(c.pendingRequests);
            return Column(
              children: [
                ExpiryBuilder(
                  requests: c.pendingRequests,
                  builder: (context, expired) => expired.isEmpty
                      ? SizedBox.shrink()
                      : _RejectExpiredBar(expired: expired),
                ),
                Expanded(
                  child: ResponsiveListView.builder(
                    maxWidth: homeTabMaxWidth,
                    itemCount: entries.length,
                    itemBuilder: (context, index) => switch (entries[index]) {
                      DateTime day => DayHeader(day: day),
                      BunkerRequest req => RequestTile(
                        request: req,
                        app: controller.repository.bunker.getApp(
                          req.originalRequest,
                        )!,
                        onTap: () =>
                            context.go(AppRoutes.pendingRequest(req.key)),
                      ),
                      _ => null,
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// Rejects [expired], the pending requests whose apps have probably stopped
/// waiting, which answers those that still do.
class _RejectExpiredBar extends StatefulWidget {
  final List<BunkerRequest> expired;

  const _RejectExpiredBar({required this.expired});

  @override
  State<_RejectExpiredBar> createState() => _RejectExpiredBarState();
}

class _RejectExpiredBarState extends State<_RejectExpiredBar> {
  bool _rejecting = false;

  Future<void> _reject() async {
    final bunker = Repository.of(context).bunker;
    setState(() => _rejecting = true);
    try {
      await Future.wait([
        for (final request in widget.expired)
          bunker.rejectRequest(
            request.originalRequest,
            decision: RequestDecision.user,
          ),
      ]);
    } finally {
      if (mounted) setState(() => _rejecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      children: [
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: homeTabMaxWidth),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: _rejecting ? null : _reject,
                  icon: Icon(Icons.block),
                  label: Text(
                    l10n.rejectExpiredRequests(widget.expired.length),
                  ),
                ),
              ),
            ),
          ),
        ),
        Divider(height: 1),
      ],
    );
  }
}
