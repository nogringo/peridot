import 'dart:async';

import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_nip46/dostr_nip46.dart';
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
  Completer<void>? _abandoned;
  bool _isClosed = false;

  /// Adds the account [login] logs in with, then calls [onAccountAdded]. A
  /// later call, [cancelSignerLogin] or [dispose] abandons it, which completes
  /// the future that [login] gets.
  Future<void> loginWithSigner(
    Future<(SignerAccount, NostrSigner)> Function(Future<void> abandoned) login,
  ) async {
    if (_isClosed) return;
    _abandonLogin();
    final abandoned = _abandoned = Completer<void>();
    isSignerConnecting = true;
    signerError = null;
    update();

    SignerLoginError? error;
    try {
      final (account, signer) = await login(abandoned.future);
      if (abandoned.isCompleted) {
        unawaited(closeSigner(signer));
      } else if (!await repository.addSignerAccount(account, signer)) {
        unawaited(closeSigner(signer));
        error = SignerLoginError.alreadyAdded;
      }
    } on BunkerConnectCancelledException {
      // Only an abandoned login throws it.
    } on SignerRequestRejectedException {
      error = SignerLoginError.rejected;
    } on SignerRequestException {
      error = SignerLoginError.failed;
    } finally {
      if (!abandoned.isCompleted) {
        isSignerConnecting = false;
        signerError = error;
        update();
      }
    }

    if (!abandoned.isCompleted && error == null) onAccountAdded();
  }

  @override
  void dispose() {
    _isClosed = true;
    _abandonLogin();
    super.dispose();
  }

  void _abandonLogin() {
    _abandoned?.complete();
    _abandoned = null;
  }

  void cancelSignerLogin() {
    _abandonLogin();
    isSignerConnecting = false;
    update();
  }

  void showSignerError(SignerLoginError error) {
    signerError = error;
    update();
  }
}
