import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_nip07/dostr_nip07.dart';
import 'package:dostr_nip49/dostr_nip49.dart';
import 'package:dostr_nip55/dostr_nip55.dart';
import 'package:go_router/go_router.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/signer_login.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/signer_account.dart';
import 'package:peridot/screens/add_privkey/signer_app_dialog.dart';
import 'package:peridot/services/android_signer.dart';
import 'package:peridot/utils/parse_private_key.dart';
import 'package:peridot/controllers/repository.dart';

class AddPrivkeyController extends Controller with SignerLogin {
  @override
  final Repository repository;

  @override
  final void Function() onAccountAdded;

  /// Offers to back up the account of the pubkey, once [createAccount] added it.
  final void Function(String pubkey) onAccountCreated;

  AddPrivkeyController(
    this.repository, {
    required this.onAccountAdded,
    required this.onAccountCreated,
  });

  final privkeyFieldController = TextEditingController();
  final ncryptsecPasswordFieldController = TextEditingController();
  bool isNcryptsec = false;
  bool isPrivkeyVisible = false;
  bool isPasswordVisible = false;
  bool _isCreatingAccount = false;
  String? privkeyError;
  String? passwordError;

  String get privkey => privkeyFieldController.text.trim().toLowerCase();
  String get password => ncryptsecPasswordFieldController.text.trim();

  bool get canUseBrowserExtension => kIsWeb;
  bool get canUseSignerApp => Nip55SignerApp.isSupported;

  @override
  void dispose() {
    privkeyFieldController.dispose();
    ncryptsecPasswordFieldController.dispose();
    super.dispose();
  }

  void onPrivkeyFieldChanged(String value) {
    isNcryptsec = privkey.startsWith("ncryptsec1");
    privkeyError = null;
    passwordError = null;
    update();
  }

  void onPasswordFieldChanged(String value) {
    if (passwordError == null) return;
    passwordError = null;
    update();
  }

  void togglePrivkeyVisibility() {
    isPrivkeyVisible = !isPrivkeyVisible;
    update();
  }

  void togglePasswordVisibility() {
    isPasswordVisible = !isPasswordVisible;
    update();
  }

  Future<void> importPrivateKey(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final String input;
    if (isNcryptsec) {
      if (password.isEmpty) {
        passwordError = l10n.pleaseEnterPassword;
        update();
        return;
      }
      final ncryptsec = Ncryptsec.tryDecode(privkey);
      if (ncryptsec == null) {
        privkeyError = l10n.invalidNcryptsec;
        update();
        return;
      }
      try {
        input = await ncryptsec.decrypt(password);
      } on Nip49Exception catch (e) {
        switch (e) {
          case Nip49WrongPasswordException():
            passwordError = l10n.decryptionFailed;
          case Nip49CostTooHighException():
            privkeyError = l10n.invalidNcryptsec;
        }
        update();
        return;
      }
    } else {
      input = privkey;
    }

    final String privateKey;
    try {
      privateKey = parsePrivateKey(input);
    } on InvalidPrivateKeyException catch (e) {
      privkeyError = _privateKeyErrorMessage(l10n, e);
      update();
      return;
    }
    final pubkey = Bip340.getPublicKey(privateKey);
    if (repository.signerAccounts.containsKey(pubkey)) {
      privkeyError = l10n.accountAlreadyAdded;
      update();
      return;
    }
    await repository.addAccount(privateKey);
    onAccountAdded();
  }

  String _privateKeyErrorMessage(
    AppLocalizations l10n,
    InvalidPrivateKeyException e,
  ) {
    return switch (e.error) {
      PrivateKeyError.empty => l10n.privateKeyRequired,
      PrivateKeyError.publicKey => l10n.publicKeyEntered,
      PrivateKeyError.invalidNsec => l10n.invalidNsec,
      PrivateKeyError.notHex => l10n.unrecognizedKeyFormat,
      PrivateKeyError.wrongLength => l10n.wrongHexKeyLength(e.input.length),
      PrivateKeyError.outOfRange => l10n.invalidPrivateKey,
    };
  }

  Future<void> createAccount() async {
    if (_isCreatingAccount) return;
    _isCreatingAccount = true;
    try {
      final keyPair = Bip340.generateKeyPair();
      await repository.addAccount(keyPair.privateKey);
      onAccountCreated(keyPair.publicKey);
    } finally {
      _isCreatingAccount = false;
    }
  }

  Future<void> loginWithBrowserExtension() async {
    if (!await Nip07Signer.waitForExtension()) {
      showSignerError(SignerLoginError.noBrowserExtension);
      return;
    }
    await loginWithSigner((_) async {
      final signer = await Nip07Signer.connect();
      return (Nip07Account(signer.publicKey), signer);
    });
  }

  /// Asks the user which signer app to use when there are several: the dialog
  /// of Android would also offer Peridot.
  Future<void> loginWithSignerApp(BuildContext context) async {
    final apps = await AndroidSigner.otherSignerApps();
    if (apps.isEmpty) {
      showSignerError(SignerLoginError.noSignerApp);
      return;
    }
    if (!context.mounted) return;
    final app = apps.length == 1
        ? apps.single
        : await SignerAppDialog.show(context, apps);
    if (app == null) return;

    await loginWithSigner((_) async {
      final signerApp = Nip55SignerApp(package: app.package);
      final login = await signerApp.login();
      final signer = Nip55Signer(publicKey: login.pubkey, signerApp: signerApp);
      return (Nip55Account(signer.publicKey, package: app.package), signer);
    });
  }

  /// Opens the remote signer login under the current page, from the settings
  /// or not.
  void openRemoteSigner(BuildContext context) {
    context.go('${GoRouterState.of(context).uri.path}/remote-signer');
  }
}
