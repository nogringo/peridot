import 'package:dostr_nip19/dostr_nip19.dart';
import 'package:peridot/services/app_lock.dart';
import 'package:peridot/utils/copy_secret.dart';
import 'package:peridot/utils/toast_utils.dart';
import 'package:flutter/widgets.dart';
import 'package:toastification/toastification.dart';
import 'package:dostr_nip49/dostr_nip49.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';

class BackupAccountController extends Controller {
  final Repository repository;
  final String pubkey;
  final passwordFieldController = TextEditingController();
  bool canEncrypt = false;
  bool isPasswordVisible = false;
  bool hasCopiedBackup = false;

  BackupAccountController(this.repository, this.pubkey);

  void onPasswordFieldChanged(String value) {
    canEncrypt = value.trim().isNotEmpty;
    update();
  }

  void togglePasswordVisibility() {
    isPasswordVisible = !isPasswordVisible;
    update();
  }

  Future<bool> _confirmUser() async => await AppLock.to?.confirmUser() ?? true;

  Future<void> copySecureBackup(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final password = passwordFieldController.text.trim();
    if (password.isEmpty) {
      toastification.show(
        context: context,
        title: Text(l10n.pleaseEnterPassword),
        type: ToastificationType.error,
        autoCloseDuration: Duration(seconds: 5),
        alignment: Alignment.bottomRight,
        showProgressBar: true,
      );
      return;
    }
    if (!await _confirmUser()) return;

    try {
      final privateKey = repository.privateKeyOf(pubkey);
      if (privateKey == null) {
        throw Exception('Account not found');
      }

      // Encrypt with NIP-49
      final encryptedKey = (await Ncryptsec.encrypt(
        privateKey,
        password,
      )).encode();

      // Copy to clipboard
      await copySecret(encryptedKey);
      showCopyToast();

      // Clear password field for security
      passwordFieldController.clear();
      canEncrypt = false;
      hasCopiedBackup = true;
      update();
    } catch (e) {
      if (!context.mounted) return;
      toastification.show(
        context: context,
        title: Text(l10n.backupFailed),
        description: Text(e.toString()),
        type: ToastificationType.error,
        autoCloseDuration: Duration(seconds: 5),
        alignment: Alignment.bottomRight,
        showProgressBar: true,
      );
    }
  }

  Future<void> copyUnsecureBackup(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    if (!await _confirmUser()) return;

    try {
      final privateKey = repository.privateKeyOf(pubkey);
      if (privateKey == null) {
        throw Exception('Account not found');
      }

      // Convert to nsec format
      final nsec = Nsec(privateKey).encode();

      // Copy to clipboard
      await copySecret(nsec);
      showCopyToast();
      hasCopiedBackup = true;
      update();
    } catch (e) {
      if (!context.mounted) return;
      toastification.show(
        context: context,
        title: Text(l10n.copyFailed),
        description: Text(e.toString()),
        type: ToastificationType.error,
        autoCloseDuration: Duration(seconds: 5),
        alignment: Alignment.bottomRight,
        showProgressBar: true,
      );
    }
  }

  @override
  void dispose() {
    passwordFieldController.dispose();
    super.dispose();
  }
}
