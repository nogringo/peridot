import 'package:material_ui/material_ui.dart';
import 'package:peridot/widgets/profile.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/add_application/add_application_controller.dart';

class ChooseAccountView extends StatelessWidget {
  final AddApplicationController controller;

  const ChooseAccountView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...Repository.to.usersPubkeys.map((pubkey) {
          TextStyle? titleStyle;
          Widget? trailing;
          void Function()? onTap;

          final isSelected = controller.selectedPubkey == pubkey;
          if (isSelected) {
            titleStyle = TextStyle(
              color: Theme.of(context).colorScheme.primary,
            );
            trailing = Icon(
              Icons.check_circle,
              color: Theme.of(context).colorScheme.primary,
            );
          } else {
            onTap = () => controller.selectAccount(pubkey);
          }

          return ListTile(
            leading: ProfilePicture(pubkey: pubkey),
            title: ProfileName(pubkey: pubkey, style: titleStyle),
            trailing: trailing,
            onTap: onTap,
          );
        }),
        SizedBox(height: 16),
        TextButton(
          onPressed: controller.chooseAccountStepDone,
          child: Text(AppLocalizations.of(context)!.continueButton),
        ),
      ],
    );
  }
}
