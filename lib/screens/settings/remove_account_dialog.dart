import 'package:material_ui/material_ui.dart';
import 'package:dostr_nip19/dostr_nip19.dart';
import 'package:peridot/widgets/profile.dart';
import 'package:peridot/l10n/app_localizations.dart';

class RemoveAccountDialog extends StatelessWidget {
  final String pubkey;

  const RemoveAccountDialog({super.key, required this.pubkey});

  @override
  Widget build(BuildContext context) {
    final npub = Npub(pubkey).encode();
    final l10n = AppLocalizations.of(context)!;

    return AlertDialog(
      title: Text(l10n.removeAccount),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ProfilePicture(pubkey: pubkey),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ProfileName(
                      pubkey: pubkey,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      npub,
                      style: Theme.of(context).textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(l10n.removeAccountConfirm),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(l10n.remove),
        ),
      ],
    );
  }
}
