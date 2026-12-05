import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/screens/manage_app/rename_app_dialog.dart';

/// Actions on an app, shared by its page and its context menu in the list.
abstract final class AppActions {
  static Future<void> rename(BuildContext context, App app) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => RenameAppDialog(name: app.name),
    );
    if (name == null) return;

    // updateApp replaces the whole app, so start from its current state.
    final current = Repository.bunker.apps
        .where((a) => a.appPubkey == app.appPubkey)
        .firstOrNull;
    if (current == null) return;
    Repository.bunker.updateApp(current.copyWith(name: name));
  }

  static void setEnabled(App app, bool isEnabled) {
    if (isEnabled) {
      Repository.bunker.enableApp(app);
    } else {
      Repository.bunker.disableApp(app);
    }
  }

  /// Once the user confirms, gives [app] the rules that allow every request,
  /// see [Bunker.allowEverything], and answers the pending requests they match.
  static Future<void> allowEverything(BuildContext context, App app) async {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.allowEverythingConfirmTitle),
        content: Text(l10n.allowEverythingConfirmMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.allowEverything),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    for (final rule in Repository.bunker.allowEverything(app)) {
      await Repository.to.answerPendingRequests(app, rule);
    }
  }

  /// Returns whether the user confirmed and the app was deleted.
  static Future<bool> delete(BuildContext context, App app) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.deleteApplication),
        content: Text(
          l10n.deleteApplicationConfirm(app.name ?? l10n.unnamedApp),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return false;

    await Repository.to.removeApp(app);
    return true;
  }
}
