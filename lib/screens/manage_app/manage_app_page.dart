import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/manage_app/manage_app_controller.dart';
import 'package:peridot/screens/manage_app/widgets/activity_view.dart';
import 'package:peridot/screens/manage_app/widgets/advanced_view.dart';
import 'package:peridot/screens/manage_app/widgets/connected_account_view.dart';
import 'package:peridot/screens/manage_app/widgets/disabled_app_banner.dart';
import 'package:peridot/screens/manage_app/widgets/pending_requests_view.dart';
import 'package:peridot/screens/manage_app/widgets/permissions_view.dart';
import 'package:peridot/screens/manage_app/widgets/trust_level_view.dart';
import 'package:peridot/widgets/app_menu.dart';
import 'package:peridot/widgets/responsive_list_view.dart';
import 'package:peridot/widgets/not_found_page.dart';

class ManageAppPage extends StatefulWidget {
  final String appPubkey;

  const ManageAppPage({super.key, required this.appPubkey});

  @override
  State<ManageAppPage> createState() => _ManageAppPageState();
}

class _ManageAppPageState extends State<ManageAppPage> {
  late final ManageAppController controller;
  late final Listenable listenable;

  @override
  void initState() {
    super.initState();
    controller = ManageAppController(widget.appPubkey);
    listenable = Listenable.merge([controller, Repository.to]);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void _leave() {
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final app = controller.app;
        final l10n = AppLocalizations.of(context)!;
        if (app == null) {
          return NotFoundPage(
            title: l10n.appNotFound,
            message: l10n.appNotFoundMessage,
          );
        }
        return Scaffold(
          appBar: AppBar(
            title: Text(
              app.name ?? l10n.unnamedApp,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              AppMenuButton(app: app, onDeleted: _leave),
              SizedBox(width: 8),
            ],
          ),
          body: ResponsiveListView(
            padding: EdgeInsets.fromLTRB(12, 0, 12, 24),
            children: [
              if (!app.isEnabled)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: DisabledAppBanner(onEnable: controller.enable),
                ),
              PendingRequestsView(controller: controller),
              ConnectedAccountView(controller: controller),
              TrustLevelView(controller: controller),
              PermissionsView(controller: controller),
              ActivityView(controller: controller),
              AdvancedView(controller: controller),
            ],
          ),
        );
      },
    );
  }
}
