import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/add_application/account_picker.dart';
import 'package:peridot/screens/add_application/add_application_controller.dart';

class ChooseAccountView extends StatelessWidget {
  final AddApplicationController controller;

  const ChooseAccountView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AccountPicker(
          pubkeys: controller.repository.usersPubkeys,
          selected: controller.selectedPubkey,
          onSelected: controller.selectAccount,
        ),
        SizedBox(height: 16),
        TextButton(
          onPressed: controller.chooseAccountStepDone,
          child: Text(AppLocalizations.of(context)!.continueButton),
        ),
      ],
    );
  }
}
