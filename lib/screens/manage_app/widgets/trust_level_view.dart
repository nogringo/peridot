import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/manage_app/manage_app_controller.dart';
import 'package:peridot/widgets/page_section.dart';
import 'package:peridot/widgets/trust_level_picker.dart';

class TrustLevelView extends StatelessWidget {
  final ManageAppController controller;

  const TrustLevelView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return PageSection(
      title: AppLocalizations.of(context)!.trustLevel,
      child: TrustLevelPicker(
        mode: controller.app!.authorisationMode,
        onChanged: controller.updateAuthorisationMode,
      ),
    );
  }
}
