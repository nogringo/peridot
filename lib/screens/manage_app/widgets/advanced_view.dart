import 'package:dostr_nip19/dostr_nip19.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/manage_app/manage_app_controller.dart';
import 'package:peridot/screens/request/widgets/values_table.dart'
    show monospace;
import 'package:peridot/widgets/border_area_view.dart';
import 'package:peridot/widgets/details_table.dart';
import 'package:peridot/widgets/folded_area.dart';
import 'package:peridot/widgets/page_section.dart';

/// The options few apps need, and how the bunker reaches the app.
class AdvancedView extends StatelessWidget {
  final ManageAppController controller;

  const AdvancedView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final app = controller.app!;
    return PageSection(
      title: l10n.advanced,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BorderAreaView(
            padding: const EdgeInsets.all(8),
            child: Column(
              children: [
                SwitchListTile(
                  shape: borderAreaTileShape,
                  title: Text(l10n.removeClientTag),
                  subtitle: Text(l10n.removeClientTagDescription),
                  value: app.removeClientTag,
                  onChanged: controller.removeClientTagChange,
                ),
                SwitchListTile(
                  shape: borderAreaTileShape,
                  title: Text(l10n.listenOnUserPubkey),
                  subtitle: Text(
                    controller.canListenOnUserPubkey
                        ? l10n.listenOnUserPubkeyDescription
                        : l10n.listenOnUserPubkeyUnavailable,
                  ),
                  value: app.listenOnUserPubkey,
                  // still turns off, for an app that had it before
                  onChanged:
                      controller.canListenOnUserPubkey || app.listenOnUserPubkey
                      ? controller.listenOnUserPubkeyChange
                      : null,
                ),
              ],
            ),
          ),
          SizedBox(height: 16),
          FoldedArea(
            title: l10n.connectionDetails,
            child: DetailsTable(
              rows: [
                (
                  l10n.appKey,
                  SelectableText(
                    Npub(app.appPubkey).encode(),
                    style: monospace,
                  ),
                ),
                (l10n.relays, SelectableText(app.relays.join('\n'))),
                if (app.previousRelays.isNotEmpty)
                  (
                    l10n.previousRelays,
                    SelectableText(app.previousRelays.join('\n')),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
