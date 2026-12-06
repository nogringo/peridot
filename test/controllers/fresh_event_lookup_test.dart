import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/controllers/repository.dart';

import '../bunker/mocks/mock_relay.dart';

void main() {
  late MockRelay relay;
  late RelayManager relayManager;

  setUp(() async {
    relay = MockRelay();
    await relay.startServer();
    relayManager = RelayManager(
      nostrTransportFactory: webSocketTransportFactory(),
    );
  });

  tearDown(() async {
    await relayManager.dispose();
    await relay.stopServer();
  });

  test('each lookup asks the relays again, and sees a version signed since '
      'the last one', () async {
    final relays = [RelayUrl.parse(relay.url)];
    final lookUp = freshEventLookup(
      RelayReqs(
        relayManager: relayManager,
        eventVerifier: Bip340EventVerifier(),
      ),
      relays: relays,
    );
    final publishes = RelayPublishes(relayManager: relayManager);
    final signer = const Bip340SignerFactory().createWithNewKeyPair();

    Future<void> publishRelayList(String url, int createdAt) async {
      final event = await signer.sign(
        Nip01Event(
          pubkey: signer.publicKey,
          kind: 10002,
          tags: [
            ['r', url],
          ],
          content: '',
          createdAt: createdAt,
        ),
      );
      await publishes.publish(event, relays: relays).done;
    }

    Future<List<List<String>>?> currentTags() async =>
        switch (await lookUp(10002, signer.publicKey)) {
          EventFound(:final event) => event.tags,
          _ => null,
        };

    await publishRelayList('wss://a.example.com', 1700000000);
    expect(await currentTags(), [
      ['r', 'wss://a.example.com'],
    ]);

    await publishRelayList('wss://b.example.com', 1700000001);
    expect(await currentTags(), [
      ['r', 'wss://b.example.com'],
    ]);
  });
}
