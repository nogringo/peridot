import 'package:flutter_zxing/flutter_zxing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/add_remote_signer/add_remote_signer_controller.dart';
import 'package:peridot/widgets/border_area_view.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/routes/app_routes.dart';

class AddRemoteSignerPage extends StatefulWidget {
  const AddRemoteSignerPage({super.key});

  @override
  State<AddRemoteSignerPage> createState() => _AddRemoteSignerPageState();
}

class _AddRemoteSignerPageState extends State<AddRemoteSignerPage> {
  late final c = AddRemoteSignerController(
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
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.remoteSigner)),
      body: ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          return SingleChildScrollView(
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
                    _NostrConnectView(controller: c),
                    SizedBox(height: 16),
                    _BunkerUrlView(controller: c),
                    if (c.isSignerConnecting || c.signerError != null) ...[
                      SizedBox(height: 16),
                      _LoginStatusView(controller: c),
                    ],
                    SizedBox(height: kToolbarHeight),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _BunkerUrlView extends StatelessWidget {
  final AddRemoteSignerController controller;

  const _BunkerUrlView({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final c = controller;
    return BorderAreaView(
      padding: EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.connectWithBunkerUrl,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: 8),
          TextField(
            controller: c.bunkerUrlFieldController,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: l10n.bunkerUrl,
              hintText: l10n.bunkerUrlHint,
              errorText: c.isBunkerUrlInvalid ? l10n.invalidBunkerUrl : null,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            onChanged: c.onBunkerUrlChanged,
            onSubmitted: (_) => c.connectWithBunkerUrl(),
          ),
          SizedBox(height: 12),
          FilledButton(
            onPressed: c.bunkerUrl.isNotEmpty && !c.isSignerConnecting
                ? c.connectWithBunkerUrl
                : null,
            child: Text(l10n.connect),
          ),
        ],
      ),
    );
  }
}

class _NostrConnectView extends StatelessWidget {
  final AddRemoteSignerController controller;

  const _NostrConnectView({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final c = controller;
    return BorderAreaView(
      padding: EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.connectWithNostrConnectUrl,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          SizedBox(height: 8),
          if (c.isRelayConnectionLost) ...[
            Text(
              l10n.relayConnectionLost,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            SizedBox(height: 12),
            OutlinedButton(
              onPressed: c.renewNostrConnect,
              child: Text(l10n.newLink),
            ),
          ] else ...[
            Text(l10n.scanOrPasteInYourSigner),
            SizedBox(height: 12),
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: BarcodeView(
                  c.nostrConnect.nostrConnectURL,
                  // The link is long: less correction, larger modules.
                  writer: const BarcodeWriter(
                    BarcodeFormat.qrCode,
                    errorCorrection: ErrorCorrection.low,
                  ),
                  // 4 pixels for each of its 77 modules, margin included.
                  width: 308,
                ),
              ),
            ),
            SizedBox(height: 12),
            OutlinedButton(
              onPressed: c.copyNostrConnectUrl,
              child: Text(l10n.copyLink),
            ),
          ],
        ],
      ),
    );
  }
}

class _LoginStatusView extends StatelessWidget {
  final AddRemoteSignerController controller;

  const _LoginStatusView({required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final c = controller;
    final authUrl = c.authUrl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (c.isSignerConnecting) ...[
          Text(l10n.waitingForSigner),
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
          if (authUrl != null) ...[
            SizedBox(height: 16),
            Text(l10n.approveInYourSigner),
            SizedBox(height: 8),
            SelectableText(authUrl),
            SizedBox(height: 8),
            OutlinedButton(
              onPressed: c.copyAuthUrl,
              child: Text(l10n.copyLink),
            ),
          ],
        ],
        if (c.signerError case final error?)
          Text(
            error.text(l10n),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}
