import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/manage_app/manage_app_controller.dart';
import 'package:peridot/widgets/border_area_view.dart';
import 'package:peridot/widgets/trust_level_picker.dart';

class TrustLevelView extends StatelessWidget {
  final ManageAppController controller;

  const TrustLevelView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final appMode = controller.app!.authorisationMode;
    return BorderAreaView(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Text(
              l10n.trustLevel,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: TrustLevelPicker(
              mode: appMode,
              onChanged: controller.updateAuthorisationMode,
            ),
          ),
          SizedBox(height: 8),
        ],
      ),
    );
  }
}
