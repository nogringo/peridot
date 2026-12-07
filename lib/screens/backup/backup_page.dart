import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/backup/backup_controller.dart';
import 'package:peridot/widgets/empty_state_view.dart';
import 'package:peridot/widgets/password_field.dart';
import 'package:peridot/widgets/responsive_list_view.dart';

class BackupPage extends StatefulWidget {
  const BackupPage({super.key});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  late final c = BackupController(Repository.of(context));

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.backUpPeridot)),
      body: ListenableBuilder(
        listenable: c,
        builder: (context, _) => c.isSaved
            ? Semantics(
                liveRegion: true,
                child: EmptyStateView(
                  icon: Icons.check_circle_outline,
                  title: l10n.backupSaved,
                  message: l10n.backupPasswordWarning,
                ),
              )
            : _BackupForm(controller: c),
      ),
    );
  }
}

class _BackupForm extends StatelessWidget {
  final BackupController controller;

  const _BackupForm({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final c = controller;
    void save() => c.save(dialogTitle: l10n.backUpPeridot);

    return ResponsiveListView(
      padding: EdgeInsets.symmetric(horizontal: 16),
      children: [
        Text(l10n.backupDescription),
        SizedBox(height: 24),
        PasswordField(
          controller: c.passwordFieldController,
          label: l10n.password,
          helperText: l10n.backupPasswordWarning,
          enabled: !c.isSaving,
        ),
        SizedBox(height: 16),
        PasswordField(
          controller: c.repeatFieldController,
          label: l10n.repeatPassword,
          errorText: c.passwordsDiffer ? l10n.passwordsDiffer : null,
          enabled: !c.isSaving,
          onSubmitted: save,
        ),
        SizedBox(height: 16),
        FilledButton(
          onPressed: c.canSave ? save : null,
          child: Text(l10n.saveBackup),
        ),
        if (c.isSaving) ...[SizedBox(height: 16), LinearProgressIndicator()],
        if (c.hasFailed) ...[
          SizedBox(height: 16),
          Text(
            l10n.fileError,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        SizedBox(height: kToolbarHeight),
      ],
    );
  }
}
