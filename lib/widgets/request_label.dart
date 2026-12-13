import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/utils/translate_permission.dart';
import 'package:peridot/widgets/profile.dart';
import 'package:peridot/widgets/rule_details.dart' show isEncryption;

/// The permission [request] needs, with the other party of an encryption or a
/// decryption, such as `Decrypt (NIP-44) with Alice`.
class RequestLabel extends StatelessWidget {
  final AppRequest request;

  /// The account of the app, which [request] may name as its other party.
  final String? userPubkey;

  const RequestLabel({
    super.key,
    required this.request,
    required this.userPubkey,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final permission = translatePermission(context, request.commandString);
    final otherParty = request.otherParty;
    if (otherParty == null) return Text(permission);
    if (otherParty == userPubkey) {
      return Text(l10n.permissionForYourself(permission));
    }
    return ProfileBuilder(
      pubkey: otherParty,
      builder: (context, profile) {
        final name = profile?.name ?? shortNpub(otherParty);
        return Text(
          isEncryption(request.command.method)
              ? l10n.permissionFor(permission, name)
              : l10n.permissionWith(permission, name),
        );
      },
    );
  }
}
