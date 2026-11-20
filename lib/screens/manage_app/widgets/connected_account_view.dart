import 'package:material_ui/material_ui.dart';
import 'package:dostr_nip19/dostr_nip19.dart';
import 'package:peridot/widgets/profile.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/manage_app/manage_app_controller.dart';
import 'package:peridot/widgets/border_area_view.dart';

class ConnectedAccountView extends StatelessWidget {
  final ManageAppController controller;

  const ConnectedAccountView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return BorderAreaView(
      padding: EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.connectedAccount,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: ProfilePicture(pubkey: controller.app!.userPubkey),
            title: ProfileName(pubkey: controller.app!.userPubkey),
            subtitle: Text(Npub(controller.app!.appPubkey).encode()),
            trailing: IconButton(
              tooltip: l10n.switchAccount,
              onPressed: () => controller.openSwitchAccountDialog(context),
              icon: Icon(Icons.swap_horiz),
            ),
          ),
        ],
      ),
    );
  }
}
