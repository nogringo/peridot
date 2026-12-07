import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/add_privkey/add_privkey_controller.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/widgets/page_section.dart';

class AddPrivkeyPage extends StatefulWidget {
  const AddPrivkeyPage({super.key});

  @override
  State<AddPrivkeyPage> createState() => _AddPrivkeyPageState();
}

class _AddPrivkeyPageState extends State<AddPrivkeyPage> {
  late final c = AddPrivkeyController(
    Repository.of(context),
    onAccountAdded: () {
      if (mounted) context.go(AppRoutes.applications);
    },
    onAccountCreated: (pubkey) {
      if (!mounted) return;
      context.go('${GoRouterState.of(context).matchedLocation}/backup/$pubkey');
    },
  );

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final l10n = AppLocalizations.of(context)!;
        return Scaffold(
          appBar: AppBar(title: Text(l10n.addAnAccount)),
          body: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              MediaQuery.paddingOf(context).bottom,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 400),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PageSection(
                      title: l10n.existingAccount,
                      child: _ImportKeyView(controller: c),
                    ),
                    SizedBox(height: 24),
                    _OrDivider(),
                    PageSection(
                      title: l10n.newAccount,
                      child: OutlinedButton(
                        onPressed: c.createAccount,
                        child: Text(l10n.create),
                      ),
                    ),
                    SizedBox(height: 24),
                    _OrDivider(),
                    PageSection(
                      title: l10n.useASigner,
                      description: l10n.useASignerDescription,
                      child: _SignerLoginView(controller: c),
                    ),
                    // the settings offer it too, once there are some
                    if (c.repository.usersPubkeys.isEmpty) ...[
                      SizedBox(height: 24),
                      _OrDivider(),
                      PageSection(
                        title: l10n.restoreBackup,
                        description: l10n.restoreBackupDescription,
                        child: OutlinedButton(
                          onPressed: () =>
                              context.go(AppRoutes.firstRestoreBackup),
                          child: Text(l10n.restore),
                        ),
                      ),
                    ],
                    SizedBox(height: kToolbarHeight),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ImportKeyView extends StatelessWidget {
  final AddPrivkeyController controller;

  const _ImportKeyView({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final c = controller;
    final border = OutlineInputBorder(borderRadius: BorderRadius.circular(16));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: c.privkeyFieldController,
          obscureText: !c.isPrivkeyVisible,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: l10n.nsecNcryptsecOrHex,
            errorText: c.privkeyError,
            border: border,
            suffixIcon: IconButton(
              onPressed: c.togglePrivkeyVisibility,
              tooltip: c.isPrivkeyVisible
                  ? l10n.hidePrivateKey
                  : l10n.showPrivateKey,
              icon: Icon(
                c.isPrivkeyVisible ? Icons.visibility_off : Icons.visibility,
              ),
            ),
          ),
          onChanged: c.onPrivkeyFieldChanged,
        ),
        if (c.isNcryptsec) ...[
          SizedBox(height: 12),
          TextField(
            controller: c.ncryptsecPasswordFieldController,
            obscureText: !c.isPasswordVisible,
            decoration: InputDecoration(
              labelText: l10n.ncryptsecPassword,
              errorText: c.passwordError,
              border: border,
              suffixIcon: IconButton(
                onPressed: c.togglePasswordVisibility,
                tooltip: c.isPasswordVisible
                    ? l10n.hidePassword
                    : l10n.showPassword,
                icon: Icon(
                  c.isPasswordVisible ? Icons.visibility_off : Icons.visibility,
                ),
              ),
            ),
            onChanged: c.onPasswordFieldChanged,
          ),
        ],
        SizedBox(height: 8),
        FilledButton(
          onPressed: () => c.importPrivateKey(context),
          child: Text(l10n.importKey),
        ),
      ],
    );
  }
}

class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Divider()),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            AppLocalizations.of(context)!.or,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(child: Divider()),
      ],
    );
  }
}

class _SignerLoginView extends StatelessWidget {
  final AddPrivkeyController controller;

  const _SignerLoginView({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final c = controller;
    final isIdle = !c.isSignerConnecting;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (c.canUseBrowserExtension) ...[
          OutlinedButton.icon(
            onPressed: isIdle ? c.loginWithBrowserExtension : null,
            icon: Icon(Icons.extension),
            label: Text(l10n.browserExtension),
          ),
          SizedBox(height: 8),
        ],
        if (c.canUseSignerApp) ...[
          OutlinedButton.icon(
            onPressed: isIdle ? () => c.loginWithSignerApp(context) : null,
            icon: Icon(Icons.phone_android),
            label: Text(l10n.signerApp),
          ),
          SizedBox(height: 8),
        ],
        OutlinedButton.icon(
          onPressed: isIdle ? () => c.openRemoteSigner(context) : null,
          icon: Icon(Icons.cloud_outlined),
          label: Text(l10n.remoteSigner),
        ),
        if (c.isSignerConnecting) ...[
          SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: LinearProgressIndicator()),
              SizedBox(width: 8),
              TextButton(
                onPressed: c.cancelSignerLogin,
                child: Text(l10n.cancel),
              ),
            ],
          ),
        ],
        if (c.signerError case final error?) ...[
          SizedBox(height: 8),
          Text(
            error.text(l10n),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
      ],
    );
  }
}
