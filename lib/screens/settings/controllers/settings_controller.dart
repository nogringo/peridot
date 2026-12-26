import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/services.dart';
import 'package:dostr_core/dostr_core.dart' show RelayUrl;
import 'package:dostr_nip19/dostr_nip19.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/utils/rename_account.dart';
import 'package:peridot/utils/toast_utils.dart';
import 'package:nativeapi/nativeapi.dart' show LaunchAtLogin;
import 'package:peridot/config.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/settings/remove_account_dialog.dart';

class SettingsController extends Controller {
  static late final SettingsController to;

  final Repository repository;

  SettingsController(this.repository);

  final newRelayFieldController = TextEditingController();
  String? newRelayError;
  bool isAutoStartEnabled = false;

  bool get supportsAutoStart =>
      !kIsWeb &&
      [
        TargetPlatform.macOS,
        TargetPlatform.windows,
        TargetPlatform.linux,
      ].contains(defaultTargetPlatform);

  // The runners start hidden in the tray with --hidden. macOS ignores
  // arguments and detects the login launch itself.
  late final LaunchAtLogin? _launchAtLogin =
      LaunchAtLogin.createWithIdAndDisplayName(appTitle, appTitle)
        ?..setProgram(Platform.resolvedExecutable, const ['--hidden']);

  void checkAutoStartStatus() {
    if (!supportsAutoStart) return;
    try {
      isAutoStartEnabled = _launchAtLogin?.isEnabled ?? false;
      // isEnabled ignores arguments, so rewrite the entry: older ones lack
      // --hidden and open the window.
      if (isAutoStartEnabled) _launchAtLogin!.enable();
    } catch (e) {
      isAutoStartEnabled = false;
    }
    update();
  }

  void toggleAutoStart() {
    final launchAtLogin = _launchAtLogin;
    if (launchAtLogin == null) return;

    if (isAutoStartEnabled) {
      launchAtLogin.disable();
    } else {
      launchAtLogin.enable();
    }
    isAutoStartEnabled = launchAtLogin.isEnabled;
    update();
  }

  void handleAccountMenuAction(
    BuildContext context,
    String action,
    String pubkey,
  ) {
    switch (action) {
      case 'rename':
        renameAccount(context, pubkey);
        break;
      case 'copy':
        copyNpubToClipboard(context, pubkey);
        break;
      case 'backup':
        showBackupAccount(context, pubkey);
        break;
      case 'remove':
        removeAccount(context, pubkey);
        break;
    }
  }

  void copyNpubToClipboard(BuildContext context, String pubkey) {
    final npub = Npub(pubkey).encode();
    Clipboard.setData(ClipboardData(text: npub));
    showCopyToast(context);
  }

  void showBackupAccount(BuildContext context, String pubkey) {
    context.go(AppRoutes.backupAccount(pubkey));
  }

  void removeAccount(BuildContext context, String pubkey) async {
    final shouldRemove = await showDialog<bool>(
      context: context,
      builder: (_) => RemoveAccountDialog(
        pubkey: pubkey,
        appCount: repository.appsOf(pubkey).length,
      ),
    );

    if (shouldRemove != true) return;

    await repository.removeAccount(pubkey);
  }

  void clearNewRelayError() {
    if (newRelayError == null) return;
    newRelayError = null;
    update();
  }

  Future<void> addDefaultBunkerRelay(BuildContext context) async {
    final input = newRelayFieldController.text;
    if (input.trim().isEmpty) return;

    final l10n = AppLocalizations.of(context)!;
    final relays = repository.bunker.defaultBunkerRelays;
    final relay = RelayUrl.fromUserInput(input);
    if (relay == null) {
      newRelayError = l10n.notARelayAddress;
      update();
      return;
    }
    if (relays.any((r) => RelayUrl.tryParse(r) == relay)) {
      newRelayError = l10n.relayAlreadyAdded;
      update();
      return;
    }

    relays.add(relay);
    newRelayFieldController.clear();
    update();
    await repository.saveBunkerState();
  }
}
