import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/settings/controllers/settings_controller.dart';
import 'package:peridot/services/background_service.dart';
import 'package:peridot/services/notification_service.dart';
import 'package:peridot/services/request_window.dart';
import 'package:peridot/services/tray_service.dart';
import 'package:peridot/services/update_checker.dart';
import 'package:peridot/widgets/border_area_view.dart';

class SystemSettingsView extends StatelessWidget {
  const SystemSettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final settingsController = SettingsController.to;
    final notificationService = NotificationService.to;
    final l10n = AppLocalizations.of(context)!;

    final toggles = [
      if (settingsController.supportsAutoStart)
        ListenableBuilder(
          listenable: settingsController,
          builder: (context, _) => SwitchListTile(
            title: Text(l10n.startOnSystemStartup),
            subtitle: Text(l10n.startOnSystemStartupDescription),
            value: settingsController.isAutoStartEnabled,
            onChanged: (_) => settingsController.toggleAutoStart(),
          ),
        ),
      if (TrayService.isSupported)
        ValueListenableBuilder(
          valueListenable: TrayService.to.closeToTray,
          builder: (context, closeToTray, _) => SwitchListTile(
            title: Text(l10n.closeToTray),
            subtitle: Text(l10n.closeToTrayDescription),
            value: closeToTray,
            onChanged: TrayService.to.setCloseToTray,
          ),
        ),
      if (RequestWindow.to case final requestWindow?)
        ValueListenableBuilder(
          valueListenable: requestWindow.isEnabled,
          builder: (context, isEnabled, _) => SwitchListTile(
            title: Text(l10n.showWindowOnRequest),
            subtitle: Text(l10n.showWindowOnRequestDescription),
            value: isEnabled,
            onChanged: requestWindow.setEnabled,
          ),
        ),
      if (BackgroundService.to case final backgroundService?)
        ValueListenableBuilder(
          valueListenable: backgroundService.isEnabled,
          builder: (context, isEnabled, _) => SwitchListTile(
            title: Text(l10n.runInBackground),
            subtitle: Text(l10n.runInBackgroundDescription),
            value: isEnabled,
            onChanged: backgroundService.setEnabled,
          ),
        ),
      if (NotificationService.isSupported)
        ValueListenableBuilder(
          valueListenable: notificationService.isNotificationEnabled,
          builder: (context, isNotificationEnabled, _) => SwitchListTile(
            title: Text(l10n.notifications),
            subtitle: Text(l10n.notificationsDescription),
            value: isNotificationEnabled,
            onChanged: (value) async {
              await notificationService.setNotificationsEnabled(value);
            },
          ),
        ),
      // On the web, the check only asks the site that serves Peridot.
      if (UpdateChecker.to case final checker? when !kIsWeb)
        ValueListenableBuilder(
          valueListenable: checker.isEnabled,
          builder: (context, isEnabled, _) => SwitchListTile(
            title: Text(l10n.checkForUpdates),
            subtitle: Text(l10n.checkForUpdatesDescription),
            value: isEnabled,
            onChanged: checker.setEnabled,
          ),
        ),
    ];

    if (toggles.isEmpty) return const SizedBox.shrink();

    return BorderAreaView(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              l10n.systemSettings,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          SizedBox(height: 16),
          ...toggles,
          // Obx(
          //   () => SwitchListTile(
          //     title: Text(l10n.useTor),
          //     subtitle: Text(l10n.useTorComingSoon),
          //     value: controller.isTorEnabled.value,
          //     onChanged: null,
          //   ),
          // ),
        ],
      ),
    );
  }
}
