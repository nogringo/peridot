import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/settings/controllers/settings_controller.dart';
import 'package:peridot/widgets/border_area_view.dart';

class DefaultBunkerRelaysView extends StatelessWidget {
  const DefaultBunkerRelaysView({super.key});

  @override
  Widget build(BuildContext context) {
    final repository = Repository.of(context);
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;

    return BorderAreaView(
      padding: EdgeInsets.all(16),
      child: ListenableBuilder(
        listenable: SettingsController.to,
        builder: (context, _) {
          final relays = repository.bunker.defaultBunkerRelays;
          final canRemove = relays.length > 1;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.defaultBunkerRelays, style: textTheme.titleLarge),
              SizedBox(height: 8),
              Text(l10n.defaultBunkerRelaysDescription),
              SizedBox(height: 8),
              for (final relay in relays)
                // Not a ListTile: its height ignores the button's tap target.
                ConstrainedBox(
                  constraints: BoxConstraints(minHeight: 40),
                  child: Row(
                    children: [
                      Expanded(child: Text(relay, style: textTheme.bodyLarge)),
                      IconButton(
                        tooltip: canRemove
                            ? l10n.removeRelay
                            : l10n.addRelayBeforeRemoving,
                        onPressed: canRemove
                            ? () => _confirmRemoveRelay(context, relay)
                            : null,
                        icon: Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
              SizedBox(height: 8),
              TextField(
                controller: SettingsController.to.newRelayFieldController,
                decoration: InputDecoration(
                  labelText: l10n.addRelay,
                  hintText: 'wss://relay.example.com',
                  errorText: SettingsController.to.newRelayError,
                  suffixIcon: IconButton(
                    tooltip: l10n.addRelay,
                    onPressed: () =>
                        SettingsController.to.addDefaultBunkerRelay(context),
                    icon: Icon(Icons.add),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                onChanged: (_) => SettingsController.to.clearNewRelayError(),
                onSubmitted: (_) =>
                    SettingsController.to.addDefaultBunkerRelay(context),
              ),
            ],
          );
        },
      ),
    );
  }

  void _confirmRemoveRelay(BuildContext context, String relay) async {
    final l10n = AppLocalizations.of(context)!;
    final repository = Repository.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.removeRelay),
        content: Text(l10n.removeRelayConfirm(relay)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.remove),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      repository.bunker.defaultBunkerRelays.remove(relay);
      SettingsController.to.update();
      await repository.saveBunkerState();
    }
  }
}
