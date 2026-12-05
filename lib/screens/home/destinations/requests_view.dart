import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/controllers/repository.dart';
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
      listenable: Repository.to,
      builder: (context, _) {
        return ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final c = controller;
            if (c.pendingRequests.isEmpty) return NoRequestsView();

            final entries = withDays(c.pendingRequests);
            return ResponsiveListView.builder(
              maxWidth: homeTabMaxWidth,
              itemCount: entries.length,
              itemBuilder: (context, index) => switch (entries[index]) {
                DateTime day => DayHeader(day: day),
                BunkerRequest req => RequestTile(
                  request: req,
                  app: Repository.bunker.getApp(req.originalRequest)!,
                  onTap: () => context.go(
                    AppRoutes.pendingRequest(req.originalRequest.id),
                  ),
                ),
                _ => null,
              },
            );
          },
        );
      },
    );
  }
}
