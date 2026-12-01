import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';

/// A [Bip340SignerFactory] whose signers count their decryptions.
class SpySignerFactory implements LocalSignerFactory {
  static const _inner = Bip340SignerFactory();

  int decryptions = 0;

  @override
  SpySigner create(String privateKey) =>
      SpySigner(_inner.create(privateKey), onDecrypt: () => decryptions++);

  @override
  NostrSigner readOnly(String publicKey) => _inner.readOnly(publicKey);

  @override
  KeyPair generateKeyPair() => _inner.generateKeyPair();

  @override
  NostrSigner createWithNewKeyPair() =>
      create(_inner.generateKeyPair().privateKey);
}

class SpySigner implements NostrSigner {
  final NostrSigner _inner;
  final void Function()? onDecrypt;

  bool isDisposed = false;

  SpySigner(this._inner, {this.onDecrypt});

  @override
  String get publicKey => _inner.publicKey;

  @override
  bool get canSign => _inner.canSign;

  @override
  Future<Nip01Event> sign(Nip01Event event) => _inner.sign(event);

  @override
  Future<String> encryptNip04({
    required String plaintext,
    required String recipientPubkey,
  }) =>
      // ignore: deprecated_member_use
      _inner.encryptNip04(
        plaintext: plaintext,
        recipientPubkey: recipientPubkey,
      );

  @override
  Future<String> decryptNip04({
    required String ciphertext,
    required String senderPubkey,
  }) {
    onDecrypt?.call();
    // ignore: deprecated_member_use
    return _inner.decryptNip04(
      ciphertext: ciphertext,
      senderPubkey: senderPubkey,
    );
  }

  @override
  Future<String> encryptNip44({
    required String plaintext,
    required String recipientPubkey,
  }) => _inner.encryptNip44(
    plaintext: plaintext,
    recipientPubkey: recipientPubkey,
  );

  @override
  Future<String> decryptNip44({
    required String ciphertext,
    required String senderPubkey,
  }) {
    onDecrypt?.call();
    return _inner.decryptNip44(
      ciphertext: ciphertext,
      senderPubkey: senderPubkey,
    );
  }

  @override
  Stream<List<PendingSignerRequest>> get pendingRequestsStream =>
      _inner.pendingRequestsStream;

  @override
  List<PendingSignerRequest> get pendingRequests => _inner.pendingRequests;

  @override
  bool cancelRequest(String requestId) => _inner.cancelRequest(requestId);

  @override
  Future<void> dispose() async {
    isDisposed = true;
    await _inner.dispose();
  }
}
