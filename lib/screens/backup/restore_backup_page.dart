import 'package:dostr_nip19/dostr_nip19.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/backup.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/backup/restore_backup_controller.dart';
import 'package:peridot/widgets/app_avatar.dart';
import 'package:peridot/widgets/page_section.dart';
import 'package:peridot/widgets/password_field.dart';
import 'package:peridot/widgets/profile.dart';
import 'package:peridot/widgets/responsive_list_view.dart';

class RestoreBackupPage extends StatefulWidget {
  const RestoreBackupPage({super.key});

  @override
  State<RestoreBackupPage> createState() => _RestoreBackupPageState();
}

class _RestoreBackupPageState extends State<RestoreBackupPage> {
  late final c = RestoreBackupController(
    Repository.of(context),
    onRestored: () {
      if (mounted) context.go(AppRoutes.applications);
    },
  );

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context)!.restoreBackup)),
      body: ListenableBuilder(
        listenable: c,
        builder: (context, _) => ResponsiveListView(
          padding: EdgeInsets.symmetric(horizontal: 16),
          children: [
            ...c.opened == null ? _file(context) : _content(context),
            if (c.isBusy) ...[SizedBox(height: 16), LinearProgressIndicator()],
            SizedBox(height: kToolbarHeight),
          ],
        ),
      ),
    );
  }

  List<Widget> _file(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final error = switch (c.error) {
      BackupError.notABackup => l10n.notABackup,
      BackupError.tooRecent => l10n.backupTooRecent,
      // under the password
      BackupError.wrongPassword => null,
      null => c.hasFileError ? l10n.fileError : null,
    };

    return [
      Text(l10n.restoreBackupDescription),
      SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: c.isBusy
            ? null
            : () => c.chooseFile(dialogTitle: l10n.restoreBackup),
        icon: Icon(Icons.folder_open),
        label: Text(c.file?.name ?? l10n.chooseFile),
      ),
      if (error != null) ...[
        SizedBox(height: 8),
        Text(
          error,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ],
      if (c.file != null) ...[
        SizedBox(height: 16),
        PasswordField(
          controller: c.passwordFieldController,
          label: l10n.password,
          errorText: c.error == BackupError.wrongPassword
              ? l10n.wrongPassword
              : null,
          enabled: !c.isBusy,
          onSubmitted: c.open,
        ),
        SizedBox(height: 16),
        FilledButton(
          onPressed: c.canOpen ? c.open : null,
          child: Text(l10n.openBackup),
        ),
      ],
    ];
  }

  List<Widget> _content(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final (:missing, :hasOthers) = c.opened!;
    final date = DateFormat.yMMMMd(l10n.localeName)
        .add_jm()
        .format(missing.createdAt);

    return [
      Text(
        l10n.backupDate(date),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      if (!c.canRestore) ...[SizedBox(height: 16), Text(l10n.nothingToRestore)],
      if (missing.pubkeys.isNotEmpty)
        PageSection(
          title: l10n.accounts,
          child: Column(
            children: [
              for (final pubkey in missing.pubkeys)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: ProfilePicture(pubkey: pubkey),
                  title: switch (missing.accountNames[pubkey]) {
                    final name? => Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    null => ProfileName(pubkey: pubkey),
                  },
                  subtitle: Text(
                    Npub(pubkey).encode(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
      if (missing.apps.isNotEmpty)
        PageSection(
          title: l10n.applications,
          description: c.hasNip46Apps ? l10n.restoreAppsWarning : null,
          child: Column(
            children: [
              for (final app in missing.apps)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: AppAvatar(app: app),
                  title: Text(
                    app.name ?? l10n.unnamedApp,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: switch (app.url) {
                    final url? => Text(
                      url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    null => null,
                  },
                ),
            ],
          ),
        ),
      if (hasOthers) ...[SizedBox(height: 16), Text(l10n.backupHasOthers)],
      if (c.canRestore) ...[
        SizedBox(height: 24),
        FilledButton(
          onPressed: c.isBusy ? null : c.restore,
          child: Text(l10n.restore),
        ),
      ],
    ];
  }
}
