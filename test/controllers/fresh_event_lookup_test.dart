import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/controllers/event_lookup.dart';

import '../bunker/mocks/mock_relay.dart';

void main() {
  late MockRelay relay;
  late RelayManager relayManager;
  late CurrentEventLookup lookUp;
  late NostrSigner signer;
  late Future<void> Function(String url, int createdAt) publishRelayList;

  setUp(() async {
    relay = MockRelay();
    await relay.startServer();
    relayManager = RelayManager(
      nostrTransportFactory: webSocketTransportFactory(),
    );
    final relays = [RelayUrl.parse(relay.url)];
    lookUp = freshEventLookup(
      RelayReqs(
        relayManager: relayManager,
        eventVerifier: Bip340EventVerifier(),
      ),
      relays: relays,
    );
    final publishes = RelayPublishes(relayManager: relayManager);
    signer = const Bip340SignerFactory().createWithNewKeyPair();
    publishRelayList = (url, createdAt) async {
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
    };
  });

  tearDown(() async {
    await relayManager.dispose();
    await relay.stopServer();
  });

  test('each lookup asks the relays again, and sees a version signed since '
      'the last one', () async {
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

  test('a lookup with a date gives only a version dated before it', () async {
    await publishRelayList('wss://a.example.com', 1700000000);

    final older = await lookUp(10002, signer.publicKey, before: 1700000001);
    expect((older as EventFound).event.createdAt, 1700000000);

    final newer = await lookUp(10002, signer.publicKey, before: 1700000000);
    expect(newer, isA<EventUnavailable>());

    final other = await lookUp(10000, signer.publicKey, before: 1700000000);
    expect(other, isA<EventNotFound>());
  });
}
