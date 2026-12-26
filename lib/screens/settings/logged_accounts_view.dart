import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:dostr_nip19/dostr_nip19.dart';
import 'package:peridot/widgets/profile.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/signer_account.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/settings/controllers/settings_controller.dart';
import 'package:peridot/widgets/border_area_view.dart';

class LoggedAccountsView extends StatelessWidget {
  const LoggedAccountsView({super.key});

  @override
  Widget build(BuildContext context) {
    final repository = Repository.of(context);
    final l10n = AppLocalizations.of(context)!;
    return BorderAreaView(
      padding: EdgeInsets.all(16),
      child: ListenableBuilder(
        listenable: repository,
        builder: (context, _) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.loggedAccounts,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              SizedBox(height: 8),
              ...repository.usersPubkeys.map((pubkey) {
                final signerAccount = repository.signerAccounts[pubkey];
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: ProfilePicture(pubkey: pubkey),
                  title: ProfileName(pubkey: pubkey),
                  isThreeLine: signerAccount != null,
                  subtitle: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (signerAccount != null)
                        Text(_signerName(l10n, signerAccount)),
                      Text(
                        Npub(pubkey).encode(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                  trailing: PopupMenuButton<String>(
                    icon: Icon(Icons.more_vert),
                    onSelected: (value) => SettingsController.to
                        .handleAccountMenuAction(context, value, pubkey),
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'rename',
                        child: Row(
                          children: [
                            Icon(Icons.edit_outlined, size: 20),
                            SizedBox(width: 8),
                            Text(l10n.rename),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'copy',
                        child: Row(
                          children: [
                            Icon(Icons.copy, size: 20),
                            SizedBox(width: 8),
                            Text(l10n.copyNpub),
                          ],
                        ),
                      ),
                      if (signerAccount == null)
                        PopupMenuItem(
                          value: 'backup',
                          child: Row(
                            children: [
                              Icon(Icons.vertical_align_bottom, size: 20),
                              SizedBox(width: 8),
                              Text(l10n.backupAccount),
                            ],
                          ),
                        ),
                      PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'remove',
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete,
                              size: 20,
                              color: Theme.of(context).colorScheme.error,
                            ),
                            SizedBox(width: 8),
                            Text(
                              l10n.removeAccount,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }),
              SizedBox(height: 8),
              OutlinedButton(
                onPressed: () {
                  context.go(AppRoutes.settingsAddPrivkey);
                },
                child: Text(l10n.addAnAccount),
              ),
            ],
          );
        },
      ),
    );
  }

  static String _signerName(AppLocalizations l10n, SignerAccount account) =>
      switch (account) {
        Nip07Account() => l10n.browserExtension,
        Nip46Account() => l10n.remoteSigner,
        Nip55Account() => l10n.signerApp,
      };
}
