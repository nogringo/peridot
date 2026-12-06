import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/widgets/profile.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/manage_app/manage_app_controller.dart';
import 'package:peridot/widgets/border_area_view.dart';
import 'package:peridot/widgets/page_section.dart';

class ConnectedAccountView extends StatelessWidget {
  final ManageAppController controller;

  const ConnectedAccountView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final userPubkey = controller.app!.userPubkey;
    return PageSection(
      title: l10n.connectedAccount,
      child: BorderAreaView(
        child: ListTile(
          leading: ProfilePicture(pubkey: userPubkey),
          title: ProfileName(pubkey: userPubkey),
          // An Android app logs in with another account by itself.
          trailing: controller.app!.connection is Nip55Connection
              ? null
              : IconButton(
                  tooltip: l10n.switchAccount,
                  onPressed: () => controller.openSwitchAccountDialog(context),
                  icon: Icon(Icons.swap_horiz),
                ),
        ),
      ),
    );
  }
}
