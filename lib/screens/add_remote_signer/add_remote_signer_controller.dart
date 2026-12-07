import 'dart:async';

import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_nip46/dostr_nip46.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:peridot/config.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/controllers/signer_login.dart';
import 'package:peridot/models/signer_account.dart';
import 'package:peridot/utils/toast_utils.dart';

class AddRemoteSignerController extends Controller with SignerLogin {
  @override
  final Repository repository;

  @override
  final void Function() onAccountAdded;

  static const _clientMetadata = Nip46ClientMetadata(
    name: appTitle,
    url: 'https://peridot.uid.ovh',
    image: 'https://peridot.uid.ovh/icons/icon-192.png',
    perms: [
      'sign_event',
      'nip04_encrypt',
      'nip04_decrypt',
      'nip44_encrypt',
      'nip44_decrypt',
    ],
  );

  final bunkerUrlFieldController = TextEditingController();
  bool isBunkerUrlInvalid = false;

  late NostrConnect nostrConnect;
  bool isRelayConnectionLost = false;
  final _closed = Completer<void>();

  /// Where the remote signer asks the user to approve the login.
  String? authUrl;

  String get bunkerUrl => bunkerUrlFieldController.text.trim();

  AddRemoteSignerController(this.repository, {required this.onAccountAdded}) {
    renewNostrConnect();
  }

  @override
  void dispose() {
    _closed.complete();
    bunkerUrlFieldController.dispose();
    super.dispose();
  }

  void onBunkerUrlChanged(String value) {
    isBunkerUrlInvalid = false;
    update();
  }

  void copyNostrConnectUrl() {
    Clipboard.setData(ClipboardData(text: nostrConnect.nostrConnectURL));
    showCopyToast();
  }

  void copyAuthUrl() {
    final url = authUrl;
    if (url == null) return;
    Clipboard.setData(ClipboardData(text: url));
    showCopyToast();
  }

  void _onAuthUrl(String url) {
    authUrl = url;
    update();
  }

  static final _hexPubkey = RegExp(r'^[0-9a-f]{64}$');

  // what connectWithBunkerUrl throws an ArgumentError without
  bool get _isBunkerUrlValid {
    final uri = Uri.tryParse(bunkerUrl);
    return uri != null &&
        uri.scheme == 'bunker' &&
        _hexPubkey.hasMatch(uri.host) &&
        (uri.queryParametersAll['relay'] ?? const []).any(
          (relay) => RelayUrl.tryParse(relay) != null,
        );
  }

  Future<void> connectWithBunkerUrl() async {
    if (!_isBunkerUrlValid) {
      isBunkerUrlInvalid = true;
      update();
      return;
    }
    final url = bunkerUrl;
    authUrl = null;
    await loginWithSigner((abandoned) async {
      final connection = await repository.remoteSigners.connectWithBunkerUrl(
        url,
        authCallback: _onAuthUrl,
        clientMetadata: _clientMetadata,
        cancel: abandoned,
      );
      return _login(connection);
    });
  }

  /// Shows a new nostrconnect:// link and waits for a remote signer to use it.
  Future<void> renewNostrConnect() async {
    final nostrConnect = this.nostrConnect = repository.remoteSigners
        .createNostrConnect(
          relays: nostrConnectRelays.map(RelayUrl.parse).toList(),
          clientMetadata: _clientMetadata,
        );
    isRelayConnectionLost = false;
    update();

    final BunkerConnection connection;
    try {
      connection = await repository.remoteSigners.connectWithNostrConnect(
        nostrConnect,
        cancel: _closed.future,
      );
    } on BunkerConnectCancelledException {
      return;
    } on SignerRequestException {
      isRelayConnectionLost = true;
      update();
      return;
    }
    // A link works once, and this login may fail or be cancelled.
    unawaited(renewNostrConnect());
    authUrl = null;
    await loginWithSigner((_) => _login(connection));
  }

  Future<(SignerAccount, NostrSigner)> _login(
    BunkerConnection connection,
  ) async {
    final signer = await repository.remoteSigners.createSigner(
      connection,
      authCallback: _onAuthUrl,
    );
    return (
      Nip46Account(signer.publicKey, connection: signer.connection),
      signer,
    );
  }
}
