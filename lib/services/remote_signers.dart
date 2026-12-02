import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_nip46/dostr_nip46.dart';

/// Disposes [signer], once a remote one ended its session, which waits up to
/// 10 seconds for the remote signer.
Future<void> closeSigner(NostrSigner signer) =>
    signer is Nip46Signer ? signer.logout() : signer.dispose();

/// Connects to NIP-46 remote signers, and restores the connections it made.
class RemoteSigners extends Bunkers {
  final RelayReqs _relayReqs;
  final RelayPublishes _relayPublishes;
  final LocalSignerFactory _signerFactory;

  RemoteSigners({
    required super.relayReqs,
    required super.relayPublishes,
    required super.signerFactory,
  }) : _relayReqs = relayReqs,
       _relayPublishes = relayPublishes,
       _signerFactory = signerFactory;

  /// The signer of [publicKey] behind a saved [connection]. Nothing reaches
  /// the remote signer until the first request.
  Nip46Signer restore(BunkerConnection connection, String publicKey) =>
      Nip46Signer(
        connection: connection,
        publicKey: publicKey,
        relayReqs: _relayReqs,
        relayPublishes: _relayPublishes,
        signerFactory: _signerFactory,
      );
}
