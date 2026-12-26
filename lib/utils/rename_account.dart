import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/widgets/rename_dialog.dart';

/// Asks the user for the name of the account of [pubkey], see
/// [Repository.accountNames].
Future<void> renameAccount(BuildContext context, String pubkey) async {
  final repository = Repository.of(context);
  final l10n = AppLocalizations.of(context)!;
  final name = await showDialog<String>(
    context: context,
    builder: (_) => RenameDialog(
      name: repository.accountNames[pubkey],
      label: l10n.accountName,
      help: l10n.accountNameHelp,
      canBeEmpty: true,
    ),
  );
  if (name == null) return;
  await repository.renameAccount(pubkey, name);
}
