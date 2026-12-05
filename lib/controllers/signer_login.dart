import 'dart:async';

import 'package:dostr_core/dostr_core.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/signer_account.dart';
import 'package:peridot/services/remote_signers.dart';

enum SignerLoginError {
  noBrowserExtension,
  noSignerApp,
  rejected,
  failed,
  alreadyAdded;

  String text(AppLocalizations l10n) => switch (this) {
    noBrowserExtension => l10n.noBrowserExtension,
    noSignerApp => l10n.noSignerApp,
    rejected => l10n.signerRejected,
    failed => l10n.signerFailed,
    alreadyAdded => l10n.accountAlreadyAdded,
  };
}

/// Adds an account whose key stays in a signer.
mixin SignerLogin on Controller {
  Repository get repository;

  /// Opens the applications once an account is added.
  void Function() get onAccountAdded;

  bool isSignerConnecting = false;
  SignerLoginError? signerError;
  int _attempt = 0;
  bool _isClosed = false;

  /// Adds the account [login] logs in with, then calls [onAccountAdded]. A
  /// later call, [cancelSignerLogin] or [dispose] abandons it.
  Future<void> loginWithSigner(
    Future<(SignerAccount, NostrSigner)> Function() login,
  ) async {
    if (_isClosed) return;
    final attempt = ++_attempt;
    isSignerConnecting = true;
    signerError = null;
    update();

    SignerLoginError? error;
    try {
      final (account, signer) = await login();
      if (attempt != _attempt) {
        unawaited(closeSigner(signer));
      } else if (!await repository.addSignerAccount(account, signer)) {
        unawaited(closeSigner(signer));
        error = SignerLoginError.alreadyAdded;
      }
    } on SignerRequestRejectedException {
      error = SignerLoginError.rejected;
    } on SignerRequestException {
      error = SignerLoginError.failed;
    } finally {
      if (attempt == _attempt) {
        isSignerConnecting = false;
        signerError = error;
        update();
      }
    }

    if (attempt == _attempt && error == null) onAccountAdded();
  }

  @override
  void dispose() {
    _isClosed = true;
    _attempt++;
    super.dispose();
  }

  void cancelSignerLogin() {
    _attempt++;
    isSignerConnecting = false;
    update();
  }

  void showSignerError(SignerLoginError error) {
    signerError = error;
    update();
  }
}
