import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/config.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/home/home_shell.dart';
import 'package:peridot/screens/settings/backup_settings_view.dart';
import 'package:peridot/screens/settings/default_bunker_relays_view.dart';
import 'package:peridot/screens/settings/logged_accounts_view.dart';
import 'package:peridot/screens/settings/security_settings_view.dart';
import 'package:peridot/screens/settings/system_settings_view.dart';
import 'package:peridot/services/app_lock.dart';
import 'package:peridot/widgets/responsive_list_view.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        // The bottom bar is hidden here, this is the way back on small screens.
        leading: isWideLayout(context)
            ? null
            : BackButton(onPressed: () => HomeScope.of(context).showLastTab()),
        title: Text(l10n.settings),
      ),
      body: ResponsiveListView(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          LoggedAccountsView(),
          SizedBox(height: 16),
          BackupSettingsView(),
          SizedBox(height: 16),
          DefaultBunkerRelaysView(),
          SizedBox(height: 16),
          if (AppLock.to case final lock?) ...[
            SecuritySettingsView(lock: lock),
            SizedBox(height: 16),
          ],
          SystemSettingsView(),
          if (appBuildName case final version?) ...[
            SizedBox(height: 16),
            SelectableText(
              '$appTitle $version',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          SizedBox(height: kToolbarHeight),
        ],
      ),
    );
  }
}
