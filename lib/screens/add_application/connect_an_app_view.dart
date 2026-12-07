import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/add_application/add_application_controller.dart';
import 'package:peridot/screens/add_application/scan_nostr_connect_page.dart';
import 'package:peridot/services/request_window.dart';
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
        BorderAreaView(
          padding: EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                AppLocalizations.of(context)!.connectWithBunkerUrl,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              SizedBox(height: 8),
              SelectableText(controller.bunkerUrl ?? ""),
              SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => controller.copyBunkerUrl(),
                child: Text(AppLocalizations.of(context)!.copyBunkerUrl),
              ),
            ],
          ),
        ),
        SizedBox(height: 16),
        NostrConnectView(controller: controller),
      ],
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
    return BorderAreaView(
      padding: EdgeInsets.all(16),
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                AppLocalizations.of(context)!.connectWithNostrConnectUrl,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              SizedBox(height: 8),
              if (ScanNostrConnectPage.isSupported) ...[
                FilledButton.icon(
                  onPressed: () => controller.scanNostrConnect(context),
                  icon: Icon(Icons.qr_code_scanner),
                  label: Text(AppLocalizations.of(context)!.scanQrCode),
                ),
                SizedBox(height: 16),
              ],
              TextField(
                controller: controller.nostrConnectFieldController,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context)!.nostrConnectUrl,
                  hintText: AppLocalizations.of(context)!.nostrConnectUrlHint,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
                onChanged: controller.onNostrConnectFieldChanged,
              ),
              SizedBox(height: 12),
              OutlinedButton(
                onPressed: controller.hasNostrConnectURL
                    ? controller.connectWithNostrConnect
                    : null,
                child: Text(AppLocalizations.of(context)!.connect),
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
