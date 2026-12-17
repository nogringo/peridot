import 'dart:async';

import 'package:flutter_zxing/flutter_zxing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/add_application/add_application_controller.dart';
import 'package:peridot/screens/add_application/scan_nostr_connect_page.dart';
import 'package:peridot/screens/request/widgets/values_table.dart'
    show monospace;
import 'package:peridot/services/request_window.dart';
import 'package:peridot/utils/toast_utils.dart' show announce;
import 'package:peridot/widgets/border_area_view.dart';

class ConnectAnAppView extends StatelessWidget {
  final AddApplicationController controller;

  const ConnectAnAppView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    if (controller.linkedApp case final app?) {
      return _LinkedAppView(controller: controller, app: app);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BunkerUrlView(controller: controller),
        SizedBox(height: 16),
        NostrConnectView(controller: controller),
      ],
    );
  }
}

class _BunkerUrlView extends StatefulWidget {
  final AddApplicationController controller;

  const _BunkerUrlView({required this.controller});

  @override
  State<_BunkerUrlView> createState() => _BunkerUrlViewState();
}

class _BunkerUrlViewState extends State<_BunkerUrlView> {
  bool _isQrShown = false;
  bool _isCopied = false;
  Timer? _copiedTimer;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  void _copy() {
    widget.controller.copyBunkerUrl();
    announce(AppLocalizations.of(context)!.copied, context);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _isCopied = false);
    });
    setState(() => _isCopied = true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final url = widget.controller.bunkerUrl ?? '';
    return BorderAreaView(
      padding: EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.appAsksForBunkerUrl, style: theme.textTheme.titleMedium),
          SizedBox(height: 4),
          Text(l10n.pasteBunkerUrlInTheApp),
          SizedBox(height: 12),
          InputDecorator(
            decoration: InputDecoration(
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              suffixIcon: Padding(
                padding: const EdgeInsetsDirectional.only(end: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: _isQrShown ? l10n.hideQrCode : l10n.showQrCode,
                      isSelected: _isQrShown,
                      onPressed: () => setState(() => _isQrShown = !_isQrShown),
                      icon: Icon(Icons.qr_code),
                    ),
                    IconButton(
                      tooltip: _isCopied ? l10n.copied : l10n.copyLink,
                      onPressed: _copy,
                      icon: Icon(_isCopied ? Icons.check : Icons.copy),
                    ),
                  ],
                ),
              ),
            ),
            child: Text(
              url,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyLarge?.merge(monospace),
            ),
          ),
          if (_isQrShown) ...[
            SizedBox(height: 16),
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: BarcodeView(
                  url,
                  writer: const BarcodeWriter(
                    BarcodeFormat.qrCode,
                    errorCorrection: ErrorCorrection.low,
                  ),
                  width: 240,
                ),
              ),
            ),
          ],
          SizedBox(height: 16),
          Row(
            children: [
              SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  l10n.waitingForTheApp,
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Says which app the link that opened the page connects.
class _LinkedAppView extends StatelessWidget {
  final AddApplicationController controller;
  final NostrConnectUrl app;

  const _LinkedAppView({required this.controller, required this.app});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return BorderAreaView(
      padding: EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              app.name ?? l10n.unnamedApp,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: switch (app.url) {
              final url? => Text(
                url,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              null => null,
            },
          ),
          SizedBox(height: 8),
          Text(l10n.connectLinkWarning),
          SizedBox(height: 16),
          ValueListenableBuilder(
            valueListenable: RequestWindow.answersLocked,
            builder: (context, isLocked, _) => FilledButton(
              onPressed: isLocked || controller.isNostrConnectConnecting
                  ? null
                  : controller.connectWithNostrConnect,
              child: Text(l10n.connect),
            ),
          ),
        ],
      ),
    );
  }
}

class NostrConnectView extends StatelessWidget {
  final AddApplicationController controller;

  const NostrConnectView({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return BorderAreaView(
      padding: EdgeInsets.all(16),
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.appShowsNostrConnectUrl,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              SizedBox(height: 4),
              Text(
                ScanNostrConnectPage.isSupported
                    ? l10n.scanOrPasteNostrConnectUrl
                    : l10n.pasteNostrConnectUrl,
              ),
              SizedBox(height: 12),
              if (ScanNostrConnectPage.isSupported) ...[
                FilledButton.icon(
                  onPressed: () => controller.scanNostrConnect(context),
                  icon: Icon(Icons.qr_code_scanner),
                  label: Text(l10n.scanQrCode),
                ),
                SizedBox(height: 16),
              ],
              TextField(
                controller: controller.nostrConnectFieldController,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  hintText: l10n.nostrConnectUrlHint,
                  errorText: controller.isNostrConnectUrlInvalid
                      ? l10n.invalidNostrConnectUrl
                      : null,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
                onChanged: controller.onNostrConnectFieldChanged,
                onSubmitted: (_) => controller.connectWithNostrConnect(),
              ),
              SizedBox(height: 12),
              FilledButton(
                onPressed: controller.canConnectWithNostrConnect
                    ? controller.connectWithNostrConnect
                    : null,
                child: Text(l10n.connect),
              ),
            ],
          ),
          if (controller.isNostrConnectConnecting)
            Positioned.fill(
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surface
                    .withValues(alpha: 0.5),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
        ],
      ),
    );
  }
}
