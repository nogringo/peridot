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
  static const _clientMetadata = Nip46ClientMetadata(
    name: appTitle,
    url: 'https://github.com/nogringo/peridot',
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
  bool isNostrConnectExpired = false;

  /// Where the remote signer asks the user to approve the login.
  String? authUrl;

  String get bunkerUrl => bunkerUrlFieldController.text.trim();

  AddRemoteSignerController() {
    renewNostrConnect();
  }

  @override
  void dispose() {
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
    await loginWithSigner(() async {
      final connection = await Repository.remoteSigners.connectWithBunkerUrl(
        url,
        authCallback: _onAuthUrl,
        clientMetadata: _clientMetadata,
      );
      return _login(connection);
    });
  }

  /// Shows a new nostrconnect:// link and waits for a remote signer to use it.
  Future<void> renewNostrConnect() async {
    final nostrConnect = this.nostrConnect = Repository.remoteSigners
        .createNostrConnect(
          relays: nostrConnectRelays.map(RelayUrl.parse).toList(),
          clientMetadata: _clientMetadata,
        );
    isNostrConnectExpired = false;
    update();

    final BunkerConnection connection;
    try {
      connection = await Repository.remoteSigners.connectWithNostrConnect(
        nostrConnect,
      );
    } on SignerRequestException {
      isNostrConnectExpired = true;
      update();
      return;
    }
    authUrl = null;
    await loginWithSigner(() => _login(connection));
  }

  Future<(SignerAccount, NostrSigner)> _login(
    BunkerConnection connection,
  ) async {
    final signer = await Repository.remoteSigners.createSigner(
      connection,
      authCallback: _onAuthUrl,
    );
    return (
      Nip46Account(signer.publicKey, connection: signer.connection),
      signer,
    );
  }
}
