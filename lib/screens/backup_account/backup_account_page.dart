import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/widgets/profile.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/backup_account/backup_account_controller.dart';
import 'package:peridot/utils/rename_account.dart';
import 'package:peridot/widgets/border_area_view.dart';
import 'package:peridot/widgets/responsive_list_view.dart';
import 'package:peridot/controllers/repository.dart';

class BackupAccountPage extends StatefulWidget {
  final String pubkey;

  /// Whether the account was just created. The page is then a step that leads
  /// to the applications and not back to the page that created it.
  final bool isNewAccount;

  const BackupAccountPage({
    super.key,
    required this.pubkey,
    this.isNewAccount = false,
  });

  @override
  State<BackupAccountPage> createState() => _BackupAccountPageState();
}

class _BackupAccountPageState extends State<BackupAccountPage> {
  late final controller = BackupAccountController(
    Repository.of(context),
    widget.pubkey,
  );

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final pubkey = widget.pubkey;

    final page = Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.isNewAccount,
        title: Text(l10n.backupThisAccount),
      ),
      body: ResponsiveListView(
        padding: EdgeInsets.symmetric(horizontal: 16),
        children: [
          if (widget.isNewAccount) ...[
            Text(l10n.newAccountBackupMessage),
            SizedBox(height: 8),
          ],
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: ProfilePicture(pubkey: pubkey),
            title: ProfileName(pubkey: pubkey),
            trailing: widget.isNewAccount
                ? IconButton(
                    tooltip: l10n.rename,
                    onPressed: () => renameAccount(context, pubkey),
                    icon: Icon(Icons.edit_outlined),
                  )
                : null,
          ),
          SizedBox(height: 16),
          SecureBackupView(controller: controller),
          SizedBox(height: 16),
          UnsecureBackupView(controller: controller),
          if (widget.isNewAccount) ...[
            SizedBox(height: 16),
            _LeaveButton(controller: controller, onPressed: _openApplications),
          ],
          SizedBox(height: kToolbarHeight),
        ],
      ),
    );
    if (!widget.isNewAccount) return page;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _openApplications();
      },
      child: page,
    );
  }

  void _openApplications() => context.go(AppRoutes.applications);
}

class _LeaveButton extends StatelessWidget {
  final BackupAccountController controller;
  final VoidCallback onPressed;

  const _LeaveButton({required this.controller, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => controller.hasCopiedBackup
          ? FilledButton(onPressed: onPressed, child: Text(l10n.continueButton))
          : TextButton(onPressed: onPressed, child: Text(l10n.later)),
    );
  }
}

class SecureBackupView extends StatelessWidget {
  final BackupAccountController controller;

  const SecureBackupView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return BorderAreaView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentGeometry.topLeft,
            child: Chip(
              label: Text(l10n.recommended),
              shape: StadiumBorder(),
              avatar: Icon(Icons.favorite),
            ),
          ),
          SizedBox(height: 8),
          Text(
            l10n.backupSecurelyWithPassword,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) {
              final isVisible = controller.isPasswordVisible;
              return TextField(
                controller: controller.passwordFieldController,
                obscureText: !isVisible,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: l10n.password,
                  suffixIcon: IconButton(
                    onPressed: controller.togglePasswordVisibility,
                    tooltip: isVisible ? l10n.hidePassword : l10n.showPassword,
                    icon: Icon(
                      isVisible ? Icons.visibility_off : Icons.visibility,
                    ),
                  ),
                ),
                onChanged: controller.onPasswordFieldChanged,
              );
            },
          ),
          SizedBox(height: 16),
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) {
              return FilledButton(
                onPressed: controller.canEncrypt
                    ? () => controller.copySecureBackup(context)
                    : null,
                child: Text(l10n.copyEncryptedVersion),
              );
            },
          ),
        ],
      ),
    );
  }
}

class UnsecureBackupView extends StatelessWidget {
  final BackupAccountController controller;

  const UnsecureBackupView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final themeData = ThemeData.from(
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.red,
        brightness: Theme.of(context).brightness,
      ),
    );
    return Theme(
      data: themeData,
      child: BorderAreaView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: AlignmentGeometry.topLeft,
              child: Chip(
                label: Text(l10n.notRecommended),
                shape: StadiumBorder(),
                avatar: Icon(Icons.warning_rounded),
              ),
            ),
            SizedBox(height: 8),
            Text(
              l10n.backupInsecurelyWithoutPassword,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(height: 8),
            FilledButton(
              onPressed: () => controller.copyUnsecureBackup(context),
              child: Text(l10n.copyUnencryptedVersion),
            ),
          ],
        ),
      ),
    );
  }
}
