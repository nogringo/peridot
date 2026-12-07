import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/widgets/border_area_view.dart';

class BackupSettingsView extends StatelessWidget {
  const BackupSettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return BorderAreaView(
      padding: EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.backup, style: Theme.of(context).textTheme.titleLarge),
          SizedBox(height: 8),
          Text(l10n.backupDescription),
          SizedBox(height: 16),
          OutlinedButton(
            onPressed: () => context.go(AppRoutes.backup),
            child: Text(l10n.backUpPeridot),
          ),
          SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => context.go(AppRoutes.restoreBackup),
            child: Text(l10n.restoreBackup),
          ),
        ],
      ),
    );
  }
}
