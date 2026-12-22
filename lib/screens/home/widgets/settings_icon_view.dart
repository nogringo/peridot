import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/services/update_checker.dart';

class SettingsIconView extends StatelessWidget {
  const SettingsIconView({super.key});

  @override
  Widget build(BuildContext context) {
    const icon = Icon(Icons.settings);
    final checker = UpdateChecker.to;
    if (checker == null) return icon;

    return ValueListenableBuilder(
      valueListenable: checker.newVersion,
      builder: (context, version, _) {
        if (version == null) return icon;

        return Badge(
          child: Icon(
            Icons.settings,
            semanticLabel: AppLocalizations.of(context)!
                .newVersionAvailable(version),
          ),
        );
      },
    );
  }
}
