import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/add_privkey/add_privkey_controller.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/routes/app_routes.dart';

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
              12,
              0,
              12,
              MediaQuery.paddingOf(context).bottom,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 400),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.createOne,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    SizedBox(height: 8),
                    FilledButton(
                      onPressed: c.createAccount,
                      child: Text(l10n.create),
                    ),
                    SizedBox(height: 16),
                    _OrDivider(),
                    SizedBox(height: 16),
                    Text(
                      l10n.importOne,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    SizedBox(height: 8),
                    TextField(
                      controller: c.privkeyFieldController,
                      obscureText: !c.isPrivkeyVisible,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: l10n.nsecNcryptsecOrHex,
                        errorText: c.privkeyError,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        suffixIcon: IconButton(
                          onPressed: c.togglePrivkeyVisibility,
                          tooltip: c.isPrivkeyVisible
                              ? l10n.hidePrivateKey
                              : l10n.showPrivateKey,
                          icon: Icon(
                            c.isPrivkeyVisible
                                ? Icons.visibility_off
                                : Icons.visibility,
                          ),
                        ),
                      ),
                      onChanged: c.onPrivkeyFieldChanged,
                    ),
                    if (c.isNcryptsec)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(height: 8),
                          Text(
                            l10n.ncryptsecPassword,
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                          TextField(
                            controller: c.ncryptsecPasswordFieldController,
                            obscureText: !c.isPasswordVisible,
                            decoration: InputDecoration(
                              labelText: l10n.yourPassword,
                              errorText: c.passwordError,
                              suffixIcon: IconButton(
                                onPressed: c.togglePasswordVisibility,
                                tooltip: c.isPasswordVisible
                                    ? l10n.hidePassword
                                    : l10n.showPassword,
                                icon: Icon(
                                  c.isPasswordVisible
                                      ? Icons.visibility_off
                                      : Icons.visibility,
                                ),
                              ),
                            ),
                            onChanged: c.onPasswordFieldChanged,
                          ),
                        ],
                      ),
                    SizedBox(height: 8),
                    FilledButton(
                      onPressed: () => c.importPrivateKey(context),
                      child: Text(l10n.importKey),
                    ),
                    SizedBox(height: 16),
                    _OrDivider(),
                    SizedBox(height: 16),
                    _SignerLoginView(controller: c),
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
        Text(l10n.useASigner, style: Theme.of(context).textTheme.titleLarge),
        SizedBox(height: 8),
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
            onPressed: isIdle ? c.loginWithSignerApp : null,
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
