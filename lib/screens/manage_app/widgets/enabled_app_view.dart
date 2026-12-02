import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/manage_app/manage_app_controller.dart';
import 'package:peridot/widgets/border_area_view.dart';

class EnabledAppView extends StatelessWidget {
  final ManageAppController controller;

  const EnabledAppView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return BorderAreaView(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          SwitchListTile(
            title: Text(l10n.enableThisApp),
            subtitle: Text(l10n.enableThisAppDescription),
            value: controller.app!.isEnabled,
            onChanged: controller.appEnableChange,
          ),
          SwitchListTile(
            title: Text(l10n.removeClientTag),
            subtitle: Text(l10n.removeClientTagDescription),
            value: controller.app!.removeClientTag,
            onChanged: controller.removeClientTagChange,
          ),
          SwitchListTile(
            title: Text(l10n.listenOnUserPubkey),
            subtitle: Text(
              controller.canListenOnUserPubkey
                  ? l10n.listenOnUserPubkeyDescription
                  : l10n.listenOnUserPubkeyUnavailable,
            ),
            value: controller.app!.listenOnUserPubkey,
            // still turns off, for an app that had it before
            onChanged:
                controller.canListenOnUserPubkey ||
                    controller.app!.listenOnUserPubkey
                ? controller.listenOnUserPubkeyChange
                : null,
          ),
        ],
      ),
    );
  }
}
