import 'dart:async';
import 'dart:convert';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_nip46/dostr_nip46.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/utils/generate_secret.dart';

import '../helpers/fixtures.dart';
import 'mocks/mock_relay.dart';
import 'mocks/spy_signer.dart';

void main() {
  late List<MockRelay> mockRelays;
  late List<String> relayUrls;
  late RelayManager rawRelayManager;
  late RelayReqs rawReqs;
  late RelayPublishes rawPublishes;
  late Bunkers bunkers;

  setUp(() async {
    mockRelays = [MockRelay(), MockRelay()];
    for (final relay in mockRelays) {
      await relay.startServer();
    }
    relayUrls = mockRelays.map((relay) => relay.url).toList();

    rawRelayManager = RelayManager(
      nostrTransportFactory: webSocketTransportFactory(),
    );
    rawReqs = RelayReqs(
      relayManager: rawRelayManager,
      eventVerifier: Bip340EventVerifier(),
    );
    rawPublishes = RelayPublishes(relayManager: rawRelayManager);
    bunkers = Bunkers(
      relayReqs: rawReqs,
      relayPublishes: rawPublishes,
      signerFactory: const Bip340SignerFactory(),
    );
  });

  tearDown(() async {
    await rawRelayManager.dispose();
    for (final relay in mockRelays) {
      await relay.stopServer();
    }
  });

  Bunker createBunker({
    List<String> privateKeys = const <String>[],
    List<NostrSigner> signers = const <NostrSigner>[],
    List<App> apps = const <App>[],
    LocalSignerFactory signerFactory = const Bip340SignerFactory(),
    // gives up a relay as soon as it drops, rather than after an hour
    bool givesUpRelays = false,
    Duration relayRetryDelay = const Duration(minutes: 1),
    DateTime Function() clock = DateTime.now,
  }) {
    final relayManager = RelayManager(
      nostrTransportFactory: webSocketTransportFactory(),
      allowReconnect: !givesUpRelays,
      unreachableRelayRetryAfter: givesUpRelays
          ? Duration.zero
          : defaultUnreachableRelayRetryAfter,
    );
    final bunker = Bunker(
      relayReqs: RelayReqs(
        relayManager: relayManager,
        eventVerifier: Bip340EventVerifier(),
      ),
      relayPublishes: RelayPublishes(relayManager: relayManager),
      signerFactory: signerFactory,
      relayRetryDelay: relayRetryDelay,
      clock: clock,
      privateKeys: privateKeys,
      signers: signers,
      apps: apps,
      defaultBunkerRelays: relayUrls,
    );

    addTearDown(() async {
      await bunker.dispose();
      await relayManager.dispose();
    });

    return bunker;
  }

  Future<void> waitUntil(bool Function() condition, String reason) async {
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (!condition()) {
      if (DateTime.now().isAfter(deadline)) throw StateError(reason);
      await Future.delayed(const Duration(milliseconds: 20));
    }
  }

  Future<void> waitForBunkerSubscriptions() => waitUntil(
    () => mockRelays.every((relay) => relay.activeSubscriptionCount > 0),
    "Bunker subscriptions never reached the mock relays",
  );

  List<RelayUrl> rawRelays() => [...relayUrls.map(RelayUrl.tryParse).nonNulls];

  /// The signer of the app for [connection], disposed after the test.
  Future<Nip46Signer> login(BunkerConnection connection) async {
    final signer = await bunkers.createSigner(connection);
    addTearDown(signer.dispose);
    return signer;
  }

  /// A request of the app, encrypted and signed, for [bunkerPubkey].
  Future<Nip01Event> nip46RequestEvent({
    required String appPrivateKey,
    required String bunkerPubkey,
    required String id,
    required String method,
    required List<Object?> params,
    bool useNip44 = true,
    int? createdAt,
  }) async {
    final appSigner = const Bip340SignerFactory().create(appPrivateKey);
    final plaintext = jsonEncode({
      "id": id,
      "method": method,
      "params": params,
    });
    final content = useNip44
        ? await appSigner.encryptNip44(
            plaintext: plaintext,
            recipientPubkey: bunkerPubkey,
          )
        // ignore: deprecated_member_use
        : await appSigner.encryptNip04(
            plaintext: plaintext,
            recipientPubkey: bunkerPubkey,
          );
    return appSigner.sign(
      Nip01Event(
        pubkey: appSigner.publicKey,
        kind: 24133,
        tags: [
          ["p", bunkerPubkey],
        ],
        content: content,
        createdAt: createdAt,
      ),
    );
  }

  /// Sends a request as the app, and returns the response of the bunker, or
  /// null when none came.
  Future<Map<String, dynamic>?> sendRawNip46Request({
    required String appPrivateKey,
    required String bunkerPubkey,
    required String method,
    required List<Object?> params,
    bool useNip44 = true,
    Duration timeout = const Duration(seconds: 3),
    List<String>? onRelays,
  }) async {
    final appSigner = const Bip340SignerFactory().create(appPrivateKey);
    final relays = [...(onRelays ?? relayUrls).map(RelayUrl.tryParse).nonNulls];

    final responses = rawReqs.req(
      relays: {
        for (final relay in relays)
          relay: [
            Filter(
              kinds: [24133],
              authors: [bunkerPubkey],
              pTags: [appSigner.publicKey],
            ),
          ],
      },
      closeOnEose: false,
    );

    Future<Map<String, dynamic>?> decrypt(Nip01Event event) async {
      try {
        final plaintext = useNip44
            ? await appSigner.decryptNip44(
                ciphertext: event.content,
                senderPubkey: bunkerPubkey,
              )
            // ignore: deprecated_member_use
            : await appSigner.decryptNip04(
                ciphertext: event.content,
                senderPubkey: bunkerPubkey,
              );
        return jsonDecode(plaintext);
      } catch (_) {
        return null;
      }
    }

    try {
      final id = generateSecret();
      final request = await nip46RequestEvent(
        appPrivateKey: appPrivateKey,
        bunkerPubkey: bunkerPubkey,
        id: id,
        method: method,
        params: params,
        useNip44: useNip44,
      );
      await rawPublishes.publish(request, relays: relays).done;

      return await responses.events
          .asyncMap((received) => decrypt(received.event))
          .firstWhere((response) => response?["id"] == id)
          .timeout(timeout);
    } on TimeoutException {
      return null;
    } finally {
      unawaited(responses.close());
    }
  }

  Future<void> waitForListening(String pubkey, {List<MockRelay>? on}) =>
      waitUntil(
        () => (on ?? mockRelays).every(
          (relay) => relay.activeFilters.any(
            (filter) => filter.pTags?.contains(pubkey) ?? false,
          ),
        ),
        "The bunker never listened to $pubkey",
      );

  App trustedApp({
    required String appPubkey,
    required String bunkerPubkey,
    required String userPubkey,
    List<Rule> rules = const [],
    bool allowEverything = true,
    bool removeClientTag = false,
    bool isEnabled = true,
    List<String>? relays,
  }) => nip46App(
    appPubkey: appPubkey,
    bunkerPubkey: bunkerPubkey,
    userPubkey: userPubkey,
    relays: relays ?? relayUrls,
    rules: rules,
    isEnabled: isEnabled,
    removeClientTag: removeClientTag,
  ).withMissingRules(allowEverything ? allowEverythingRules : const []);

  /// A started bunker with a trusted app, whose bunker key it listens to.
  Future<({Bunker bunker, App app, String appPrivateKey})> startBunkerWithApp({
    bool isEnabled = true,
    LocalSignerFactory signerFactory = const Bip340SignerFactory(),
    List<MockRelay>? on,
  }) async {
    final userKeyPair = Bip340.generateKeyPair();
    final bunkerKeyPair = Bip340.generateKeyPair();
    final appKeyPair = Bip340.generateKeyPair();
    final app = trustedApp(
      appPubkey: appKeyPair.publicKey,
      bunkerPubkey: bunkerKeyPair.publicKey,
      userPubkey: userKeyPair.publicKey,
      isEnabled: isEnabled,
      relays: on?.map((relay) => relay.url).toList(),
    );

    final bunker = createBunker(
      apps: [app],
      privateKeys: [userKeyPair.privateKey, bunkerKeyPair.privateKey],
      signerFactory: signerFactory,
    );
    bunker.start();
    await waitForListening(app.nip46.bunkerPubkey, on: on);

    return (bunker: bunker, app: app, appPrivateKey: appKeyPair.privateKey);
  }

  test("Test nostr connect url", () async {
    final userKeyPair = Bip340.generateKeyPair();

    final bunker = createBunker(privateKeys: [userKeyPair.privateKey]);
    bunker.start();

    final appName = "Test 123";

    final clientSideGeneratedNostrConnect = bunkers.createNostrConnect(
      relays: rawRelays(),
      clientMetadata: Nip46ClientMetadata(name: appName),
    );

    Future<void> runBunker() async {
      await waitForListening(clientSideGeneratedNostrConnect.publicKey);
      final app = await bunker.connectApp(
        nostrConnect: NostrConnectUrl.fromUrl(
          clientSideGeneratedNostrConnect.nostrConnectURL,
        ),
        userPubkey: userKeyPair.publicKey,
      );

      expect(app.name!, equals(appName));
    }

    Future<void> runApp() async {
      final signer = await login(
        await bunkers.connectWithNostrConnect(clientSideGeneratedNostrConnect),
      );

      expect(signer.publicKey, equals(userKeyPair.publicKey));
    }

    await Future.wait([runApp(), runBunker()]);
  });

  test("Test nostr connect url with trailling /", () async {
    final userKeyPair = Bip340.generateKeyPair();

    final bunker = createBunker(privateKeys: [userKeyPair.privateKey]);
    bunker.start();

    final appName = "Test 123";

    final clientSideGeneratedNostrConnect = bunkers.createNostrConnect(
      relays: rawRelays(),
      clientMetadata: Nip46ClientMetadata(name: appName),
    );
    final urlWithTrailingSlashes = clientSideGeneratedNostrConnect
        .nostrConnectURL
        .replaceAllMapped(
          RegExp(r"relay=([^&]+)"),
          (match) => "relay=${match[1]}${Uri.encodeComponent("/")}",
        );

    Future<void> runBunker() async {
      await waitForListening(clientSideGeneratedNostrConnect.publicKey);
      final app = await bunker.connectApp(
        nostrConnect: NostrConnectUrl.fromUrl(urlWithTrailingSlashes),
        userPubkey: userKeyPair.publicKey,
      );

      expect(app.name!, equals(appName));
    }

    Future<void> runApp() async {
      final signer = await login(
        await bunkers.connectWithNostrConnect(clientSideGeneratedNostrConnect),
      );

      expect(signer.publicKey, equals(userKeyPair.publicKey));
    }

    await Future.wait([runApp(), runBunker()]);
  });

  test("Test bunker url", () async {
    final userKeyPair = Bip340.generateKeyPair();

    final bunker = createBunker(privateKeys: [userKeyPair.privateKey]);
    bunker.start();

    final bunkerUrl = bunker.getBunkerUrl(userPubkey: userKeyPair.publicKey);
    await waitForBunkerSubscriptions();

    final connection = await bunkers.connectWithBunkerUrl(bunkerUrl);

    expect(connection, isNotNull);
  });

  test("Test bunker url 2", () async {
    final userKeyPair = Bip340.generateKeyPair();

    final bunker = createBunker(privateKeys: [userKeyPair.privateKey]);
    bunker.start();

    final bunkerUrl = bunker.getBunkerUrl(
      userPubkey: userKeyPair.publicKey,
      enableApp: true,
    );
    await waitForBunkerSubscriptions();

    final signer = await login(await bunkers.connectWithBunkerUrl(bunkerUrl));

    expect(signer.publicKey, equals(userKeyPair.publicKey));
    expect(bunker.privateKeys, hasLength(2));
  });

  test("Bunker url ignores a connect without secret", () async {
    final userKeyPair = Bip340.generateKeyPair();

    final bunker = createBunker(privateKeys: [userKeyPair.privateKey]);
    bunker.start();

    final bunkerUrl = bunker.getBunkerUrl(userPubkey: userKeyPair.publicKey);
    await waitForBunkerSubscriptions();

    final bunkerPubkey = Uri.parse(bunkerUrl).host;
    final appKeyPair = Bip340.generateKeyPair();
    final response = await sendRawNip46Request(
      appPrivateKey: appKeyPair.privateKey,
      bunkerPubkey: bunkerPubkey,
      method: "connect",
      params: [bunkerPubkey],
      timeout: const Duration(milliseconds: 500),
    );
    expect(response, isNull);

    final connection = await bunkers.connectWithBunkerUrl(bunkerUrl);

    expect(connection, isNotNull);
  });

  test("Test nostr connect url with asked permission", () async {
    final userKeyPair = Bip340.generateKeyPair();

    final bunker = createBunker();
    bunker.addPrivateKey(userKeyPair.privateKey);
    bunker.start();

    final clientSideGeneratedNostrConnect = bunkers.createNostrConnect(
      relays: rawRelays(),
      clientMetadata: const Nip46ClientMetadata(
        perms: ["nip44_encrypt", "nip44_decrypt"],
      ),
    );

    final recipientSigner = const Bip340SignerFactory().createWithNewKeyPair();

    Future<void> runBunker() async {
      await waitForListening(clientSideGeneratedNostrConnect.publicKey);
      await bunker.connectApp(
        nostrConnect: NostrConnectUrl.fromUrl(
          clientSideGeneratedNostrConnect.nostrConnectURL,
        ),
        userPubkey: userKeyPair.publicKey,
        rules: allowEverythingRules,
        enableApp: true,
      );
    }

    Future<void> runApp() async {
      final signer = await login(
        await bunkers.connectWithNostrConnect(clientSideGeneratedNostrConnect),
      );

      final clearMessage = "Hello";

      final encryptedMessage = await recipientSigner.encryptNip44(
        plaintext: clearMessage,
        recipientPubkey: signer.publicKey,
      );

      final decryptedMessage = await signer.decryptNip44(
        ciphertext: encryptedMessage,
        senderPubkey: recipientSigner.publicKey,
      );

      expect(decryptedMessage, equals(clearMessage));
    }

    await Future.wait([runApp(), runBunker()]);
  });

  test("A request of an app being added waits until it is enabled", () async {
    final userKeyPair = Bip340.generateKeyPair();

    final bunker = createBunker();
    bunker.addPrivateKey(userKeyPair.privateKey);
    bunker.start();
    final received = <AppRequest>[];
    bunker.receivedRequestsStream.listen(received.add);
    final blocked = <AnsweredRequest>[];
    bunker.blockedRequestsStream.listen(blocked.add);
    final pending = <AppRequest>[];
    bunker.pendingRequestsStream.listen(pending.add);

    final clientSideGeneratedNostrConnect = bunkers.createNostrConnect(
      relays: rawRelays(),
    );

    final recipientSigner = const Bip340SignerFactory().createWithNewKeyPair();

    Future<void> runBunker() async {
      await waitForListening(clientSideGeneratedNostrConnect.publicKey);
      await bunker.connectApp(
        nostrConnect: NostrConnectUrl.fromUrl(
          clientSideGeneratedNostrConnect.nostrConnectURL,
        ),
        userPubkey: userKeyPair.publicKey,
        rules: allowEverythingRules,
      );
    }

    Future<void> runApp() async {
      final signer = await login(
        await bunkers.connectWithNostrConnect(clientSideGeneratedNostrConnect),
      );

      final clearMessage = "Hello";

      final encryptedMessage = await recipientSigner.encryptNip44(
        plaintext: clearMessage,
        recipientPubkey: signer.publicKey,
      );

      var answered = false;
      final decrypted = signer.decryptNip44(
        ciphertext: encryptedMessage,
        senderPubkey: recipientSigner.publicKey,
      );
      unawaited(
        decrypted.then(
          (_) => answered = true,
          onError: (Object _) => answered = true,
        ),
      );
      await waitUntil(
        () => received.any(
          (request) => request.command == Nip46Commands.nip44Decrypt,
        ),
        "The bunker never received the decryption",
      );
      await Future.delayed(const Duration(milliseconds: 300));
      expect(answered, isFalse);
      expect(blocked, isEmpty);
      expect(pending, isEmpty);

      bunker.enableApp(bunker.apps.single);
      expect(await decrypted, equals(clearMessage));
    }

    await Future.wait([runApp(), runBunker()]);
  });

  test("A request of a disabled app gets an error", () async {
    final (:bunker, :app, :appPrivateKey) = await startBunkerWithApp(
      isEnabled: false,
    );

    final response = await sendRawNip46Request(
      appPrivateKey: appPrivateKey,
      bunkerPubkey: app.nip46.bunkerPubkey,
      method: "ping",
      params: [],
    );
    expect(response?["error"], isNotNull);
  });

  test("Test all bunker commands", () async {
    final userKeyPair = Bip340.generateKeyPair();

    final bunker = createBunker();
    bunker.addPrivateKey(userKeyPair.privateKey);
    bunker.start();

    final clientSideGeneratedNostrConnect = bunkers.createNostrConnect(
      relays: rawRelays(),
      clientMetadata: const Nip46ClientMetadata(
        perms: [
          "connect",
          "sign_event:1",
          "ping",
          "get_public_key",
          "nip04_encrypt",
          "nip04_decrypt",
          "nip44_encrypt",
          "nip44_decrypt",
        ],
      ),
    );

    final recipientSigner = const Bip340SignerFactory().createWithNewKeyPair();

    Future<void> runBunker() async {
      await waitForListening(clientSideGeneratedNostrConnect.publicKey);
      await bunker.connectApp(
        nostrConnect: NostrConnectUrl.fromUrl(
          clientSideGeneratedNostrConnect.nostrConnectURL,
        ),
        userPubkey: userKeyPair.publicKey,
        rules: allowEverythingRules,
        enableApp: true,
      );
    }

    Future<void> runApp() async {
      final clientSigner = await login(
        await bunkers.connectWithNostrConnect(clientSideGeneratedNostrConnect),
      );

      // sign_event:1
      final nostrEvent = Nip01Event(
        pubkey: clientSigner.publicKey,
        kind: 1,
        tags: [],
        content: "Hello",
      );
      expect(nostrEvent.sig, isNull);
      final signedNostrEvent = await clientSigner.sign(nostrEvent);
      expect(signedNostrEvent.sig, isNotEmpty);

      // ping
      final pingRes = await clientSigner.ping();
      expect(pingRes, equals("pong"));

      // get_public_key
      final reconnected = await login(clientSigner.connection);
      expect(reconnected.publicKey, equals(userKeyPair.publicKey));

      final clearMessage = "Hello";

      // nip04_encrypt
      // ignore: deprecated_member_use
      final userEncryptedNip04Message = await clientSigner.encryptNip04(
        plaintext: clearMessage,
        recipientPubkey: recipientSigner.publicKey,
      );
      // ignore: deprecated_member_use
      final recipientDecryptedNip04Message = await recipientSigner.decryptNip04(
        ciphertext: userEncryptedNip04Message,
        senderPubkey: clientSigner.publicKey,
      );
      expect(recipientDecryptedNip04Message, equals(clearMessage));

      // nip04_decrypt
      // ignore: deprecated_member_use
      final encryptedNip04Message = await recipientSigner.encryptNip04(
        plaintext: clearMessage,
        recipientPubkey: clientSigner.publicKey,
      );
      // ignore: deprecated_member_use
      final decryptedNip04Message = await clientSigner.decryptNip04(
        ciphertext: encryptedNip04Message,
        senderPubkey: recipientSigner.publicKey,
      );
      expect(decryptedNip04Message, equals(clearMessage));

      // nip44_encrypt
      final userEncryptedNip44Message = await clientSigner.encryptNip44(
        plaintext: clearMessage,
        recipientPubkey: recipientSigner.publicKey,
      );
      final recipientDecryptedNip44Message = await recipientSigner.decryptNip44(
        ciphertext: userEncryptedNip44Message,
        senderPubkey: clientSigner.publicKey,
      );
      expect(recipientDecryptedNip44Message, equals(clearMessage));

      // nip44_decrypt
      final encryptedNip44Message = await recipientSigner.encryptNip44(
        plaintext: clearMessage,
        recipientPubkey: clientSigner.publicKey,
      );
      final decryptedNip44Message = await clientSigner.decryptNip44(
        ciphertext: encryptedNip44Message,
        senderPubkey: recipientSigner.publicKey,
      );
      expect(decryptedNip44Message, equals(clearMessage));
    }

    await Future.wait([runApp(), runBunker()]);
  });

  test("Test with apps", () async {
    final userKeyPair = Bip340.generateKeyPair();
    final bunkerKeyPair = Bip340.generateKeyPair();
    final appKeyPair = Bip340.generateKeyPair();

    final app = nip46App(
      appPubkey: appKeyPair.publicKey,
      bunkerPubkey: bunkerKeyPair.publicKey,
      userPubkey: userKeyPair.publicKey,
      relays: relayUrls,
      rules: [
        for (final permission in [
          "connect",
          "sign_event:1",
          "ping",
          "get_public_key",
          "nip04_encrypt",
          "nip04_decrypt",
          "nip44_encrypt",
          "nip44_decrypt",
        ])
          Rule.fromPermission(permission),
      ],
      isEnabled: true,
    );

    final bunker = createBunker(
      apps: [app],
      privateKeys: [userKeyPair.privateKey, bunkerKeyPair.privateKey],
    );

    bunker.start();
    await waitForBunkerSubscriptions();

    final clientSigner = await login(
      BunkerConnection(
        privateKey: appKeyPair.privateKey,
        remotePubkey: bunkerKeyPair.publicKey,
        relays: rawRelays(),
      ),
    );

    final pingRes = await clientSigner.ping();
    expect(pingRes, equals("pong"));
  });

  test("A started bunker answers the apps of addAll", () async {
    final userKeyPair = Bip340.generateKeyPair();
    final bunkerKeyPair = Bip340.generateKeyPair();
    final appKeyPair = Bip340.generateKeyPair();
    final app = nip46App(
      appPubkey: appKeyPair.publicKey,
      bunkerPubkey: bunkerKeyPair.publicKey,
      userPubkey: userKeyPair.publicKey,
      relays: relayUrls,
      rules: allowEverythingRules,
      isEnabled: true,
    );
    final bunker = createBunker();
    bunker.start();

    bunker.addAll(
      privateKeys: [userKeyPair.privateKey, bunkerKeyPair.privateKey],
      apps: [app],
    );
    await waitForBunkerSubscriptions();

    final response = await sendRawNip46Request(
      appPrivateKey: appKeyPair.privateKey,
      bunkerPubkey: bunkerKeyPair.publicKey,
      method: "get_public_key",
      params: [],
    );
    expect(response?["result"], equals(userKeyPair.publicKey));
    expect(
      () => bunker.addAll(privateKeys: [], apps: [app]),
      throwsArgumentError,
    );
  });

  test("A request received from several relays is processed once", () async {
    final userKeyPair = Bip340.generateKeyPair();
    final bunkerKeyPair = Bip340.generateKeyPair();
    final appKeyPair = Bip340.generateKeyPair();

    final app = nip46App(
      appPubkey: appKeyPair.publicKey,
      bunkerPubkey: bunkerKeyPair.publicKey,
      userPubkey: userKeyPair.publicKey,
      relays: relayUrls,
      rules: allowEverythingRules,
      isEnabled: true,
    );

    final bunker = createBunker(
      apps: [app],
      privateKeys: [userKeyPair.privateKey, bunkerKeyPair.privateKey],
    );
    final processedRequests = <AnsweredRequest>[];
    bunker.processedRequestsStream.listen(processedRequests.add);

    bunker.start();
    await waitForBunkerSubscriptions();

    final clientSigner = await login(
      BunkerConnection(
        privateKey: appKeyPair.privateKey,
        remotePubkey: bunkerKeyPair.publicKey,
        relays: rawRelays(),
      ),
    );
    await clientSigner.ping();
    await Future.delayed(const Duration(milliseconds: 500));

    expect(
      processedRequests.where((r) => r.request.command == Nip46Commands.ping),
      hasLength(1),
    );
  });

  test("setRule replaces the rule with the same conditions", () async {
    final app = nip46App(
      appPubkey: Bip340.generateKeyPair().publicKey,
      bunkerPubkey: Bip340.generateKeyPair().publicKey,
      userPubkey: Bip340.generateKeyPair().publicKey,
      relays: relayUrls,
      rules: [
        Rule(method: "ping"),
        Rule(method: "sign_event", kind: 1),
      ],
    );
    final bunker = createBunker(apps: [app]);
    var changes = 0;
    bunker.changes.listen((_) => changes++);

    bunker.setRule(
      app: app,
      rule: Rule(method: "ping", action: RuleAction.reject),
    );
    expect(bunker.apps.single.rules, [
      Rule(method: "ping", action: RuleAction.reject),
      Rule(method: "sign_event", kind: 1),
    ]);

    bunker.setRule(
      app: app,
      rule: Rule(method: "sign_event"),
      replacing: Rule(method: "sign_event", kind: 1),
    );
    bunker.setRule(
      app: app,
      rule: Rule(method: "nip44_decrypt"),
    );
    expect(bunker.apps.single.rules, [
      Rule(method: "ping", action: RuleAction.reject),
      Rule(method: "sign_event"),
      Rule(method: "nip44_decrypt"),
    ]);

    await pumpEventQueue();
    expect(changes, equals(3));
  });

  test("removeRule lets the trust level decide again", () async {
    final app = nip46App(
      appPubkey: Bip340.generateKeyPair().publicKey,
      bunkerPubkey: Bip340.generateKeyPair().publicKey,
      userPubkey: Bip340.generateKeyPair().publicKey,
      relays: relayUrls,
      rules: [
        Rule(method: "ping"),
        Rule(method: "sign_event", kind: 1, action: RuleAction.reject),
      ],
      isEnabled: true,
    );
    final bunker = createBunker(apps: [app]);

    bunker.removeRule(
      app: app,
      rule: Rule(method: "sign_event", kind: 1),
    );

    final edited = bunker.apps.single;
    expect(edited.rules, [Rule(method: "ping")]);
    expect(edited.decide(signEventRequest(kind: 1)), isNull);
  });

  test("Starting twice keeps the bunker started", () async {
    final bunker = createBunker();

    bunker.start();
    bunker.start();
    await Future.delayed(const Duration(milliseconds: 100));
    expect(bunker.isStarted, isTrue);

    await bunker.stop();
    expect(bunker.isStarted, isFalse);
  });

  test("A relay that ended the REQ is listened to again", () async {
    final userKeyPair = Bip340.generateKeyPair();
    final bunkerKeyPair = Bip340.generateKeyPair();
    final appKeyPair = Bip340.generateKeyPair();
    final bunker = createBunker(
      apps: [
        trustedApp(
          appPubkey: appKeyPair.publicKey,
          bunkerPubkey: bunkerKeyPair.publicKey,
          userPubkey: userKeyPair.publicKey,
        ),
      ],
      privateKeys: [userKeyPair.privateKey, bunkerKeyPair.privateKey],
      givesUpRelays: true,
      relayRetryDelay: const Duration(milliseconds: 100),
    );
    bunker.start();
    await waitForListening(bunkerKeyPair.publicKey);

    for (final relay in mockRelays) {
      await relay.stopServer();
    }
    // the retries meanwhile find no relay
    await Future.delayed(const Duration(milliseconds: 500));
    for (final relay in mockRelays) {
      await relay.startServer();
    }
    await waitForListening(bunkerKeyPair.publicKey);

    final response = await sendRawNip46Request(
      appPrivateKey: appKeyPair.privateKey,
      bunkerPubkey: bunkerKeyPair.publicKey,
      method: "ping",
      params: [],
    );
    expect(response?["result"], equals("pong"));
  });

  test("A stopped bunker does not listen again on a relay", () async {
    final bunkerKeyPair = Bip340.generateKeyPair();
    final userKeyPair = Bip340.generateKeyPair();
    final bunker = createBunker(
      apps: [
        trustedApp(
          appPubkey: Bip340.generateKeyPair().publicKey,
          bunkerPubkey: bunkerKeyPair.publicKey,
          userPubkey: userKeyPair.publicKey,
        ),
      ],
      privateKeys: [userKeyPair.privateKey, bunkerKeyPair.privateKey],
      givesUpRelays: true,
      relayRetryDelay: const Duration(milliseconds: 100),
    );
    bunker.start();
    await waitForListening(bunkerKeyPair.publicKey);

    for (final relay in mockRelays) {
      await relay.stopServer();
    }
    await Future.delayed(const Duration(milliseconds: 50));
    await bunker.stop();
    for (final relay in mockRelays) {
      await relay.startServer();
    }
    await Future.delayed(const Duration(milliseconds: 500));

    expect(
      mockRelays.map((relay) => relay.activeSubscriptionCount),
      everyElement(0),
    );
  });

  test("Requests the bunker cannot run get an error", () async {
    final userKeyPair = Bip340.generateKeyPair();
    final bunkerKeyPair = Bip340.generateKeyPair();
    final appKeyPair = Bip340.generateKeyPair();

    final bunker = createBunker(
      apps: [
        trustedApp(
          appPubkey: appKeyPair.publicKey,
          bunkerPubkey: bunkerKeyPair.publicKey,
          userPubkey: userKeyPair.publicKey,
          removeClientTag: true,
        ),
      ],
      privateKeys: [userKeyPair.privateKey, bunkerKeyPair.privateKey],
    );

    bunker.start();
    await waitForBunkerSubscriptions();

    for (final (method, params) in [
      ("sign_event", <String>[]),
      ("sign_event", ["not json"]),
      ("sign_event", ["1"]),
      ("sign_event", ['{"content": "", "tags": []}']),
      ("sign_event", ['{"kind": 1, "content": "", "tags": "not a list"}']),
      ("nip44_encrypt", ["only a pubkey"]),
      ("unknown_method", <String>[]),
    ]) {
      final response = await sendRawNip46Request(
        appPrivateKey: appKeyPair.privateKey,
        bunkerPubkey: bunkerKeyPair.publicKey,
        method: method,
        params: params,
      );
      expect(response?["error"], isA<String>(), reason: "$method $params");
      expect(response?["result"], isNull, reason: "$method $params");
    }
  });

  test(
    "A blocked request gets an error, a pending one waits for the user",
    () async {
      final userKeyPair = Bip340.generateKeyPair();
      final bunkerKeyPair = Bip340.generateKeyPair();
      final appKeyPair = Bip340.generateKeyPair();

      final bunker = createBunker(
        apps: [
          trustedApp(
            appPubkey: appKeyPair.publicKey,
            bunkerPubkey: bunkerKeyPair.publicKey,
            userPubkey: userKeyPair.publicKey,
            rules: [Rule(method: "ping", action: RuleAction.reject)],
            allowEverything: false,
          ),
        ],
        privateKeys: [userKeyPair.privateKey, bunkerKeyPair.privateKey],
      );
      final blockedRequests = <AnsweredRequest>[];
      bunker.blockedRequestsStream.listen(blockedRequests.add);
      bunker.pendingRequestsStream.listen((request) {
        if (request.command == Nip46Commands.getPublicKey) {
          bunker.processRequest(request, decision: RequestDecision.user);
        } else {
          bunker.rejectRequest(request, decision: RequestDecision.user);
        }
      });

      bunker.start();
      await waitForBunkerSubscriptions();

      Future<Map<String, dynamic>?> send(String method, List<String> params) =>
          sendRawNip46Request(
            appPrivateKey: appKeyPair.privateKey,
            bunkerPubkey: bunkerKeyPair.publicKey,
            method: method,
            params: params,
          );

      final blocked = await send("ping", []);
      expect(blocked?["error"], contains("ping"));
      expect(
        blockedRequests.single.decision,
        equals(
          RequestDecision.rule(Rule(method: "ping", action: RuleAction.reject)),
        ),
      );

      final accepted = await send("get_public_key", []);
      expect(accepted?["result"], equals(userKeyPair.publicKey));

      final rejected = await send("sign_event", [
        jsonEncode({"kind": 1, "content": "", "tags": [], "created_at": 0}),
      ]);
      expect(rejected?["error"], equals("Request rejected"));
      expect(blockedRequests.last.decision, equals(RequestDecision.user));
    },
  );

  test(
    "An accepted request is done without waiting for the OK of every relay",
    () async {
      final userKeyPair = Bip340.generateKeyPair();
      final bunkerKeyPair = Bip340.generateKeyPair();
      final appKeyPair = Bip340.generateKeyPair();

      final bunker = createBunker(
        apps: [
          trustedApp(
            appPubkey: appKeyPair.publicKey,
            bunkerPubkey: bunkerKeyPair.publicKey,
            userPubkey: userKeyPair.publicKey,
            allowEverything: false,
          ),
        ],
        privateKeys: [userKeyPair.privateKey, bunkerKeyPair.privateKey],
      );
      final pending = bunker.pendingRequestsStream.first;

      bunker.start();
      await waitForBunkerSubscriptions();
      mockRelays.last.sendsOk = false;

      final response = sendRawNip46Request(
        appPrivateKey: appKeyPair.privateKey,
        bunkerPubkey: bunkerKeyPair.publicKey,
        method: "ping",
        params: [],
        onRelays: [mockRelays.first.url],
      );
      final request = await pending;

      await bunker
          .processRequest(request, decision: RequestDecision.user)
          .timeout(const Duration(seconds: 2));
      expect((await response)?["result"], equals("pong"));
    },
  );

  test("A request is received before a rule of its app answers it", () async {
    final userKeyPair = Bip340.generateKeyPair();
    final bunkerKeyPair = Bip340.generateKeyPair();
    final appKeyPair = Bip340.generateKeyPair();
    final bunker = createBunker(
      apps: [
        trustedApp(
          appPubkey: appKeyPair.publicKey,
          bunkerPubkey: bunkerKeyPair.publicKey,
          userPubkey: userKeyPair.publicKey,
        ),
      ],
      privateKeys: [userKeyPair.privateKey, bunkerKeyPair.privateKey],
    );
    final steps = <String>[];
    bunker.receivedRequestsStream.listen((r) => steps.add("received ${r.id}"));
    final processed = bunker.processedRequestsStream.first.then(
      (answered) => steps.add("processed ${answered.request.id}"),
    );

    bunker.start();
    await waitForBunkerSubscriptions();
    await sendRawNip46Request(
      appPrivateKey: appKeyPair.privateKey,
      bunkerPubkey: bunkerKeyPair.publicKey,
      method: "sign_event",
      params: [
        jsonEncode({"kind": 3, "content": "", "tags": []}),
      ],
    );
    await processed;

    expect(steps, hasLength(2));
    expect(steps.first, startsWith("received"));
    expect(steps.last, steps.first.replaceFirst("received", "processed"));
  });

  test(
    "The client tag goes when the event is signed, as the app is set then",
    () async {
      final userKeyPair = Bip340.generateKeyPair();
      final bunkerKeyPair = Bip340.generateKeyPair();
      final appKeyPair = Bip340.generateKeyPair();

      final bunker = createBunker(
        apps: [
          trustedApp(
            appPubkey: appKeyPair.publicKey,
            bunkerPubkey: bunkerKeyPair.publicKey,
            userPubkey: userKeyPair.publicKey,
            allowEverything: false,
          ),
        ],
        privateKeys: [userKeyPair.privateKey, bunkerKeyPair.privateKey],
      );
      final pending = bunker.pendingRequestsStream.first;
      final processed = bunker.processedRequestsStream.first;

      bunker.start();
      await waitForBunkerSubscriptions();

      final event = jsonEncode({
        "kind": 1,
        "content": "",
        "tags": [
          ["t", "nostr"],
          ["client", "Some client"],
        ],
        "created_at": 0,
      });
      final response = sendRawNip46Request(
        appPrivateKey: appKeyPair.privateKey,
        bunkerPubkey: bunkerKeyPair.publicKey,
        method: "sign_event",
        params: [event],
      );

      final request = await pending;
      expect(request.params, [event]);

      bunker.updateApp(bunker.apps.single.copyWith(removeClientTag: true));
      await bunker.processRequest(request, decision: RequestDecision.user);

      final signed = jsonDecode((await response)!["result"]);
      expect(signed["tags"], [
        ["t", "nostr"],
      ]);
      final answered = (await processed).request;
      expect(jsonDecode(answered.params.single)["tags"], signed["tags"]);
      final raw = jsonDecode(answered.raw!);
      expect(raw["id"], answered.id);
      expect(raw["method"], "sign_event");
      expect(raw["params"], [event]);
    },
  );

  test("A rule sees the client tag that the bunker removes", () async {
    final userKeyPair = Bip340.generateKeyPair();
    final bunkerKeyPair = Bip340.generateKeyPair();
    final appKeyPair = Bip340.generateKeyPair();

    final bunker = createBunker(
      apps: [
        trustedApp(
          appPubkey: appKeyPair.publicKey,
          bunkerPubkey: bunkerKeyPair.publicKey,
          userPubkey: userKeyPair.publicKey,
          rules: [
            Rule(
              method: "sign_event",
              tags: [
                ["client", "Some client"],
              ],
            ),
          ],
          allowEverything: false,
          removeClientTag: true,
        ),
      ],
      privateKeys: [userKeyPair.privateKey, bunkerKeyPair.privateKey],
    );

    bunker.start();
    await waitForBunkerSubscriptions();

    final response = await sendRawNip46Request(
      appPrivateKey: appKeyPair.privateKey,
      bunkerPubkey: bunkerKeyPair.publicKey,
      method: "sign_event",
      params: [
        jsonEncode({
          "kind": 1,
          "content": "",
          "tags": [
            ["client", "Some client"],
          ],
          "created_at": 0,
        }),
      ],
    );

    expect(jsonDecode(response!["result"])["tags"], isEmpty);
  });

  test("A NIP-04 request gets a NIP-04 response", () async {
    final userKeyPair = Bip340.generateKeyPair();
    final bunkerKeyPair = Bip340.generateKeyPair();
    final appKeyPair = Bip340.generateKeyPair();

    final bunker = createBunker(
      apps: [
        trustedApp(
          appPubkey: appKeyPair.publicKey,
          bunkerPubkey: bunkerKeyPair.publicKey,
          userPubkey: userKeyPair.publicKey,
        ),
      ],
      privateKeys: [userKeyPair.privateKey, bunkerKeyPair.privateKey],
    );

    bunker.start();
    await waitForBunkerSubscriptions();

    final response = await sendRawNip46Request(
      appPrivateKey: appKeyPair.privateKey,
      bunkerPubkey: bunkerKeyPair.publicKey,
      method: "ping",
      params: [],
      useNip44: false,
    );
    expect(response?["result"], equals("pong"));
  });

  test("An app key connected to two accounts reaches the right one", () async {
    final appKeyPair = Bip340.generateKeyPair();
    final users = [Bip340.generateKeyPair(), Bip340.generateKeyPair()];
    final bunkerKeys = [Bip340.generateKeyPair(), Bip340.generateKeyPair()];

    final bunker = createBunker(
      apps: [
        for (var i = 0; i < 2; i++)
          trustedApp(
            appPubkey: appKeyPair.publicKey,
            bunkerPubkey: bunkerKeys[i].publicKey,
            userPubkey: users[i].publicKey,
          ),
      ],
      privateKeys: [
        for (final keyPair in [...users, ...bunkerKeys]) keyPair.privateKey,
      ],
    );

    bunker.start();
    await waitForBunkerSubscriptions();

    final response = await sendRawNip46Request(
      appPrivateKey: appKeyPair.privateKey,
      bunkerPubkey: bunkerKeys[1].publicKey,
      method: "get_public_key",
      params: [],
    );
    expect(response?["result"], equals(users[1].publicKey));
  });

  test("updateApp moves an app to another account", () async {
    final appKeyPair = Bip340.generateKeyPair();
    final bunkerKeyPair = Bip340.generateKeyPair();
    final users = [Bip340.generateKeyPair(), Bip340.generateKeyPair()];
    final app = trustedApp(
      appPubkey: appKeyPair.publicKey,
      bunkerPubkey: bunkerKeyPair.publicKey,
      userPubkey: users[0].publicKey,
    );

    final bunker = createBunker(
      apps: [app],
      privateKeys: [
        for (final keyPair in [...users, bunkerKeyPair]) keyPair.privateKey,
      ],
    );
    bunker.start();
    await waitForBunkerSubscriptions();

    expect(
      () => bunker.updateApp(
        app.copyWith(userPubkey: Bip340.generateKeyPair().publicKey),
      ),
      throwsArgumentError,
    );
    expect(bunker.apps.single.userPubkey, equals(users[0].publicKey));

    bunker.updateApp(app.copyWith(userPubkey: users[1].publicKey));

    final response = await sendRawNip46Request(
      appPrivateKey: appKeyPair.privateKey,
      bunkerPubkey: bunkerKeyPair.publicKey,
      method: "get_public_key",
      params: [],
    );
    expect(response?["result"], equals(users[1].publicKey));
  });

  test(
    "A nostrconnect app is added at once and its first request is run",
    () async {
      final userKeyPair = Bip340.generateKeyPair();
      final clientKeyPair = Bip340.generateKeyPair();

      final bunker = createBunker(privateKeys: [userKeyPair.privateKey]);
      bunker.start();

      final relayParams = relayUrls.map((url) => "relay=$url").join("&");
      final app = await bunker.connectApp(
        userPubkey: userKeyPair.publicKey,
        nostrConnect: NostrConnectUrl.fromUrl(
          "nostrconnect://${clientKeyPair.publicKey}?$relayParams&secret=abc",
        ),
        rules: allowEverythingRules,
        enableApp: true,
      );
      expect(bunker.apps, contains(app));
      expect(bunker.privateKeys, hasLength(2));

      final response = await sendRawNip46Request(
        appPrivateKey: clientKeyPair.privateKey,
        bunkerPubkey: app.nip46.bunkerPubkey,
        method: "sign_event",
        params: [
          jsonEncode({
            "kind": 1,
            "content": "Hello",
            "tags": [],
            "created_at": 1700000000,
          }),
        ],
      );
      final signedEvent = jsonDecode(response!["result"]);
      expect(signedEvent["pubkey"], equals(userKeyPair.publicKey));
      expect(signedEvent["kind"], equals(1));
      expect(signedEvent["sig"], isNotEmpty);
    },
  );

  test("Removing an app forgets its bunker key", () async {
    final userKeyPair = Bip340.generateKeyPair();
    final bunkerKeyPair = Bip340.generateKeyPair();
    final app = trustedApp(
      appPubkey: Bip340.generateKeyPair().publicKey,
      bunkerPubkey: bunkerKeyPair.publicKey,
      userPubkey: userKeyPair.publicKey,
    );

    final bunker = createBunker(
      apps: [app],
      privateKeys: [userKeyPair.privateKey, bunkerKeyPair.privateKey],
    );
    var changes = 0;
    bunker.changes.listen((_) => changes++);

    bunker.removeApp(app);

    expect(bunker.apps, isEmpty);
    expect(bunker.privateKeys, equals([userKeyPair.privateKey]));
    await pumpEventQueue();
    expect(changes, equals(1));
  });

  test("A bunker url keeps its key only once an app connects", () async {
    final userKeyPair = Bip340.generateKeyPair();

    final bunker = createBunker(privateKeys: [userKeyPair.privateKey]);

    final bunkerUrl = bunker.getBunkerUrl(userPubkey: userKeyPair.publicKey);
    expect(bunker.privateKeys, equals([userKeyPair.privateKey]));
    await waitForBunkerSubscriptions();

    bunker.cancelBunkerUrl(bunkerUrl);
    await waitUntil(
      () => mockRelays.every((relay) => relay.activeSubscriptionCount == 0),
      "The bunker url subscription was never closed",
    );
  });

  test("A bunker url app logs in before being enabled", () async {
    final userKeyPair = Bip340.generateKeyPair();

    final bunker = createBunker(privateKeys: [userKeyPair.privateKey]);
    bunker.start();

    App? connectedApp;
    final bunkerUrl = bunker.getBunkerUrl(
      userPubkey: userKeyPair.publicKey,
      onConnected: (app) => connectedApp = app,
    );
    await waitForBunkerSubscriptions();

    final connection = await bunkers.connectWithBunkerUrl(bunkerUrl);
    final clientSigner = await login(connection);
    expect(clientSigner.publicKey, equals(userKeyPair.publicKey));
    expect(connectedApp?.isEnabled, isFalse);

    // only the first get_public_key is answered before the app is enabled
    await expectLater(
      bunkers.createSigner(
        connection,
        timeout: const Duration(milliseconds: 500),
      ),
      throwsA(isA<SignerRequestFailedException>()),
    );
  });

  test("Each relay only sees the pubkeys of the apps that use it", () async {
    final userKeyPair = Bip340.generateKeyPair();
    final bunkerKeys = [Bip340.generateKeyPair(), Bip340.generateKeyPair()];
    final apps = [
      for (var i = 0; i < 2; i++)
        trustedApp(
          appPubkey: Bip340.generateKeyPair().publicKey,
          bunkerPubkey: bunkerKeys[i].publicKey,
          userPubkey: userKeyPair.publicKey,
        ).withNip46(relays: [relayUrls[i]]),
    ];

    final bunker = createBunker(
      privateKeys: [
        userKeyPair.privateKey,
        for (final keyPair in bunkerKeys) keyPair.privateKey,
      ],
    );
    bunker.start();
    apps.forEach(bunker.addApp);
    await waitForBunkerSubscriptions();

    List<String> listenedPubkeys(MockRelay relay) => [
      for (final filter in relay.activeFilters) ...?filter.pTags,
    ];
    for (var i = 0; i < 2; i++) {
      expect(listenedPubkeys(mockRelays[i]), equals([bunkerKeys[i].publicKey]));
    }

    bunker.updateApp(apps[0].withNip46(listenOnUserPubkey: true));
    await waitUntil(
      () => listenedPubkeys(mockRelays[0]).contains(userKeyPair.publicKey),
      "The bunker never listened to the user pubkey",
    );
    expect(listenedPubkeys(mockRelays[1]), equals([bunkerKeys[1].publicKey]));
  });

  test("A request sent to the user pubkey needs listenOnUserPubkey", () async {
    final userKeyPair = Bip340.generateKeyPair();
    final bunkerKeyPair = Bip340.generateKeyPair();
    final appKeyPair = Bip340.generateKeyPair();
    final app = trustedApp(
      appPubkey: appKeyPair.publicKey,
      bunkerPubkey: bunkerKeyPair.publicKey,
      userPubkey: userKeyPair.publicKey,
    );

    final bunker = createBunker(
      apps: [app],
      privateKeys: [userKeyPair.privateKey, bunkerKeyPair.privateKey],
    );
    bunker.start();
    await waitForBunkerSubscriptions();

    Future<Map<String, dynamic>?> pingUserPubkey() => sendRawNip46Request(
      appPrivateKey: appKeyPair.privateKey,
      bunkerPubkey: userKeyPair.publicKey,
      method: "ping",
      params: [],
      timeout: const Duration(milliseconds: 500),
    );

    expect(await pingUserPubkey(), isNull);

    bunker.updateApp(app.withNip46(listenOnUserPubkey: true));
    await waitUntil(
      () => mockRelays.every(
        (relay) => relay.activeFilters.any(
          (filter) => filter.pTags!.contains(userKeyPair.publicKey),
        ),
      ),
      "The bunker never listened to the user pubkey",
    );

    expect((await pingUserPubkey())?["result"], equals("pong"));
  });

  test("A pending request sent to the user pubkey keeps its app", () async {
    final users = [Bip340.generateKeyPair(), Bip340.generateKeyPair()];
    final bunkerKeyPair = Bip340.generateKeyPair();
    final appKeyPair = Bip340.generateKeyPair();
    final app = trustedApp(
      appPubkey: appKeyPair.publicKey,
      bunkerPubkey: bunkerKeyPair.publicKey,
      userPubkey: users[0].publicKey,
      allowEverything: false,
    ).withNip46(listenOnUserPubkey: true);

    final bunker = createBunker(
      apps: [app],
      privateKeys: [
        for (final user in users) user.privateKey,
        bunkerKeyPair.privateKey,
      ],
    );
    bunker.start();
    await waitForListening(users[0].publicKey);

    final pending = bunker.pendingRequestsStream.first;
    final response = sendRawNip46Request(
      appPrivateKey: appKeyPair.privateKey,
      bunkerPubkey: users[0].publicKey,
      method: "ping",
      params: [],
    );
    final request = await pending;

    bunker.updateApp(
      app
          .withNip46(listenOnUserPubkey: false)
          .copyWith(userPubkey: users[1].publicKey),
    );

    expect(bunker.getApp(request)?.id, app.id);
    await bunker.processRequest(request, decision: RequestDecision.user);
    expect((await response)?["result"], equals("pong"));
  });

  test("A rule without kind applies to the kinds without one", () {
    final app = trustedApp(
      appPubkey: Bip340.generateKeyPair().publicKey,
      bunkerPubkey: Bip340.generateKeyPair().publicKey,
      userPubkey: Bip340.generateKeyPair().publicKey,
      rules: [
        Rule(method: "sign_event"),
        Rule(method: "sign_event", kind: 0, action: RuleAction.reject),
      ],
      allowEverything: false,
    );
    final bunker = createBunker(apps: [app]);

    expect(app.decide(signEventRequest(kind: 1))?.isAllowed, isTrue);
    expect(app.decide(signEventRequest(kind: 0))?.isAllowed, isFalse);

    bunker.setRule(
      app: app,
      rule: Rule(method: "sign_event", action: RuleAction.reject),
    );
    bunker.setRule(
      app: app,
      rule: Rule(method: "sign_event", kind: 1),
    );

    final edited = bunker.apps.single;
    expect(edited.decide(signEventRequest(kind: 1))?.isAllowed, isTrue);
    expect(edited.decide(signEventRequest(kind: 7))?.isAllowed, isFalse);
    expect(edited.rules, hasLength(3));
  });

  test("An app answers with what decided: disabled or a rule", () {
    App appWith({
      List<Rule> rules = const [],
      bool allowEverything = false,
      bool isEnabled = true,
    }) => trustedApp(
      appPubkey: "app",
      bunkerPubkey: "bunker",
      userPubkey: "user",
      rules: rules,
      allowEverything: allowEverything,
      isEnabled: isEnabled,
    );

    expect(
      appWith(
        rules: [Rule(method: "ping")],
        isEnabled: false,
      ).decide(request("ping")),
      equals((isAllowed: false, decision: RequestDecision.appDisabled)),
    );
    final rejectKind1 = Rule(
      method: "sign_event",
      kind: 1,
      action: RuleAction.reject,
    );
    expect(
      appWith(
        rules: [rejectKind1],
        allowEverything: true,
      ).decide(signEventRequest(kind: 1)),
      equals((isAllowed: false, decision: RequestDecision.rule(rejectKind1))),
    );
    expect(
      appWith(rules: [Rule(method: "sign_event")])
          .decide(signEventRequest(kind: 1)),
      equals((
        isAllowed: true,
        decision: RequestDecision.rule(Rule(method: "sign_event")),
      )),
    );
    expect(
      appWith(allowEverything: true).decide(request("nip44_decrypt")),
      equals((
        isAllowed: true,
        decision: RequestDecision.rule(Rule(method: "nip44_decrypt")),
      )),
    );
    expect(
      appWith(rules: [Rule(method: "ping")]).decide(request("nip44_decrypt")),
      isNull,
    );
  });

  test("A rule can match the tags and the content of the event", () {
    final app = trustedApp(
      appPubkey: "app",
      bunkerPubkey: "bunker",
      userPubkey: "user",
      rules: [
        Rule(
          method: "sign_event",
          kind: 30078,
          tags: [
            ["d", "seen_notifications_at"],
          ],
        ),
        Rule(method: "sign_event", kind: 1, content: "gm"),
      ],
      allowEverything: false,
    );

    bool? allows(
      int kind, {
      List<List<String>> tags = const [],
      String? content,
    }) => app
        .decide(signEventRequest(kind: kind, tags: tags, content: content))
        ?.isAllowed;

    expect(
      allows(
        30078,
        tags: [
          ["d", "seen_notifications_at"],
          ["client", "jumble"],
        ],
      ),
      isTrue,
    );
    expect(
      allows(
        30078,
        tags: [
          ["d", "other"],
        ],
      ),
      isNull,
    );
    expect(
      allows(
        30078,
        tags: [
          ["d", "seen_notifications_at", "extra"],
        ],
      ),
      isNull,
    );
    expect(allows(1, content: "gm"), isTrue);
    expect(allows(1, content: "gn"), isNull);
  });

  test("A rule can match the other party of an encryption", () {
    final app = trustedApp(
      appPubkey: "app",
      bunkerPubkey: "bunker",
      userPubkey: "user",
      rules: [Rule(method: "nip44_decrypt", pubkey: "friend")],
      allowEverything: false,
    );

    expect(
      app.decide(request("nip44_decrypt", params: ["friend", "x"]))?.isAllowed,
      isTrue,
    );
    expect(
      app.decide(request("nip44_decrypt", params: ["other", "x"])),
      isNull,
    );
    expect(
      app.decide(request("nip44_encrypt", params: ["friend", "x"])),
      isNull,
    );
  });

  test("The narrowest rules decide, and refusing wins among them", () {
    final dTag = ["d", "seen_notifications_at"];
    final allowAppData = Rule(method: "sign_event", kind: 30078);
    final askSeen = Rule(
      method: "sign_event",
      kind: 30078,
      tags: [dTag],
      action: RuleAction.ask,
    );
    final rejectContent = Rule(
      method: "sign_event",
      content: "secret",
      action: RuleAction.reject,
    );
    final app = trustedApp(
      appPubkey: "app",
      bunkerPubkey: "bunker",
      userPubkey: "user",
      rules: [allowAppData, askSeen, rejectContent],
    );

    final seen = signEventRequest(kind: 30078, tags: [dTag]);
    expect(app.decidingRule(seen), askSeen);
    // an ask rule leaves it to the user, even under a broader allow
    expect(app.decide(seen), isNull);

    expect(app.decidingRule(signEventRequest(kind: 30078)), allowAppData);

    // neither covers the other: the refusal wins
    final secret = signEventRequest(
      kind: 30078,
      tags: [dTag],
      content: "secret",
    );
    expect(app.decidingRule(secret), rejectContent);
    expect(app.decide(secret)?.isAllowed, isFalse);

    // without a narrower rule, the broadest decides
    expect(
      app.decidingRule(signEventRequest(kind: 1)),
      Rule(method: "sign_event"),
    );
    expect(app.decide(signEventRequest(kind: 1))?.isAllowed, isTrue);
  });

  test("The rule of a request has every condition, and matches it", () {
    final event = signEventRequest(
      kind: 7,
      tags: [
        ["e", "note"],
        [],
      ],
      content: "+",
    );
    final rule = Rule.forRequest(event, action: RuleAction.reject);
    expect(
      rule,
      Rule(
        method: "sign_event",
        kind: 7,
        tags: [
          ["e", "note"],
        ],
        content: "+",
        action: RuleAction.reject,
      ),
    );
    expect(rule.matches(event), isTrue);

    expect(
      Rule.forRequest(request("nip04_encrypt", params: ["friend", "hi"])),
      Rule(method: "nip04_encrypt", pubkey: "friend"),
    );
    expect(Rule.forRequest(request("ping")), Rule(method: "ping"));
  });

  test("A permission becomes a rule without widening", () {
    expect(Rule.fromPermission("ping"), Rule(method: "ping"));
    expect(
      Rule.fromPermission("sign_event:1", action: RuleAction.reject),
      Rule(method: "sign_event", kind: 1, action: RuleAction.reject),
    );
    // never matches, as the permission never did
    expect(
      Rule.fromPermission("sign_event:note"),
      Rule(method: "sign_event:note"),
    );
  });

  test("The permissions saved by an older version become rules", () {
    final saved = {
      "appPubkey": "a" * 64,
      "bunkerPubkey": "b" * 64,
      "userPubkey": "c" * 64,
      "relays": ["wss://relay.example.com"],
      "permissions": [
        {"command": "sign_event:1", "isAllowed": true},
        {"command": "nip44_decrypt", "isAllowed": false},
      ],
      "authorisationMode": "AuthorisationMode.allwaysAsk",
    };

    final app = App.fromJson(saved);
    expect(app.rules, [
      Rule(method: "sign_event", kind: 1),
      Rule(method: "nip44_decrypt", action: RuleAction.reject),
    ]);

    final resaved =
        jsonDecode(jsonEncode(app.toJson())) as Map<String, dynamic>;
    expect(resaved.containsKey("permissions"), isFalse);
    expect(App.fromJson(resaved).rules, app.rules);
  });

  test("The trust levels saved by an older version become rules", () {
    Map<String, dynamic> saved(String mode, [List<Rule> rules = const []]) => {
      "appPubkey": "a" * 64,
      "bunkerPubkey": "b" * 64,
      "userPubkey": "c" * 64,
      "relays": ["wss://relay.example.com"],
      "rules": [for (final rule in rules) rule.toJson()],
      "authorisationMode": mode,
      "isEnabled": true,
    };

    final rejectDecrypt = Rule(
      method: "nip44_decrypt",
      action: RuleAction.reject,
    );
    final trusted = App.fromJson(saved("fullyTrust", [rejectDecrypt]));
    expect(trusted.rules.first, rejectDecrypt);
    expect(trusted.rules, hasLength(allowEverythingRules.length));
    expect(trusted.missingRules(allowEverythingRules), isEmpty);
    expect(
      trusted.decide(request("nip44_decrypt", params: ["p", "x"]))?.isAllowed,
      isFalse,
    );
    expect(trusted.decide(signEventRequest(kind: 0))?.isAllowed, isTrue);

    expect(App.fromJson(saved("allowCommonRequests")).rules, [
      Rule(method: "connect"),
      Rule(method: "get_public_key"),
    ]);
    expect(App.fromJson(saved("alwaysAsk")).rules, isEmpty);

    final resaved =
        jsonDecode(jsonEncode(trusted.toJson())) as Map<String, dynamic>;
    expect(resaved.containsKey("authorisationMode"), isFalse);
    expect(App.fromJson(resaved).rules, trusted.rules);
  });

  test("Allowing everything keeps the rules the app has", () {
    final rejectDecrypt = Rule(
      method: "nip44_decrypt",
      action: RuleAction.reject,
    );
    final askProfile = Rule(
      method: "sign_event",
      kind: 0,
      action: RuleAction.ask,
    );
    final app = trustedApp(
      appPubkey: "app",
      bunkerPubkey: "bunker",
      userPubkey: "user",
      rules: [rejectDecrypt, askProfile],
      allowEverything: false,
    );
    final bunker = createBunker(apps: [app]);

    final added = bunker.allowEverything(app);
    expect(added, hasLength(allowEverythingRules.length - 1));
    expect(added, isNot(contains(Rule(method: "nip44_decrypt"))));

    final edited = bunker.apps.single;
    expect(edited.rules.take(2), [rejectDecrypt, askProfile]);
    expect(
      edited.decide(request("nip44_decrypt", params: ["p", "x"]))?.isAllowed,
      isFalse,
    );
    expect(edited.decide(signEventRequest(kind: 0)), isNull);
    expect(edited.decide(signEventRequest(kind: 1))?.isAllowed, isTrue);
    expect(bunker.allowEverything(edited), isEmpty);
  });

  test("A rule keeps all its conditions when saved", () {
    final rule = Rule(
      method: "sign_event",
      kind: 30078,
      tags: [
        ["d", "seen_notifications_at"],
      ],
      content: "",
      action: RuleAction.ask,
    );
    final saved = jsonDecode(jsonEncode(rule.toJson())) as Map<String, dynamic>;
    expect(Rule.fromJson(saved), rule);

    final decision = RequestDecision.rule(rule);
    final savedDecision =
        jsonDecode(jsonEncode(decision.toJson())) as Map<String, dynamic>;
    expect(RequestDecision.fromJson(savedDecision), decision);
  });

  test("A rule given while a request waits can answer it", () async {
    final userKeyPair = Bip340.generateKeyPair();
    final bunkerKeyPair = Bip340.generateKeyPair();
    final appKeyPair = Bip340.generateKeyPair();
    final app = trustedApp(
      appPubkey: appKeyPair.publicKey,
      bunkerPubkey: bunkerKeyPair.publicKey,
      userPubkey: userKeyPair.publicKey,
      allowEverything: false,
    );
    final bunker = createBunker(
      apps: [app],
      privateKeys: [userKeyPair.privateKey, bunkerKeyPair.privateKey],
    );
    final processed = bunker.processedRequestsStream.first;
    bunker.pendingRequestsStream.listen((request) async {
      expect(await bunker.answerAsDecided(request), isFalse);
      final rule = Rule.forRequest(request);
      bunker.setRule(app: app, rule: rule);
      expect(await bunker.answerAsDecided(request), isTrue);
    });

    bunker.start();
    await waitForBunkerSubscriptions();

    final response = await sendRawNip46Request(
      appPrivateKey: appKeyPair.privateKey,
      bunkerPubkey: bunkerKeyPair.publicKey,
      method: "sign_event",
      params: [
        jsonEncode({
          "kind": 30078,
          "content": "",
          "tags": [
            ["d", "seen_notifications_at"],
          ],
          "created_at": 0,
        }),
      ],
    );

    expect(jsonDecode(response?["result"])["kind"], 30078);
    expect((await processed).decision.reason, equals(DecisionReason.rule));
  });

  test("Apps are added and edited through the bunker", () async {
    final bunker = createBunker();
    var changes = 0;
    bunker.changes.listen((_) => changes++);
    final app = trustedApp(
      appPubkey: Bip340.generateKeyPair().publicKey,
      bunkerPubkey: Bip340.generateKeyPair().publicKey,
      userPubkey: Bip340.generateKeyPair().publicKey,
    );

    expect(() => bunker.apps.add(app), throwsUnsupportedError);
    expect(() => app.rules.add(Rule(method: "ping")), throwsUnsupportedError);

    bunker.addApp(app);
    expect(() => bunker.addApp(app), throwsArgumentError);
    bunker.disableApp(app);
    expect(bunker.apps.single.isEnabled, isFalse);
    bunker.enableApp(app);
    expect(bunker.apps.single.isEnabled, isTrue);
    bunker.updateApp(app.copyWith(name: "Renamed"));

    expect(bunker.apps.single.name, equals("Renamed"));
    expect(bunker.apps.single.isEnabled, isTrue);
    await pumpEventQueue();
    expect(changes, equals(4));
  });

  test("A bunker url escapes its relays", () {
    final relay = "wss://relay.example.com/?token=a&b=c";
    final url = BunkerUrl(pubkey: "a" * 64, relays: [relay], secret: "s").url;

    expect(
      url,
      startsWith("bunker://${"a" * 64}?relay=wss://relay.example.com/"),
    );
    expect(Uri.parse(url).queryParametersAll["relay"], equals([relay]));
    expect(Uri.parse(url).queryParameters["secret"], equals("s"));
  });

  test("An invalid nostrconnect url throws a FormatException", () {
    expect(
      () => NostrConnectUrl.fromUrl("https://example.com"),
      throwsFormatException,
    );
    expect(
      () => NostrConnectUrl.fromUrl("nostrconnect://${"a" * 64}?secret=s"),
      throwsFormatException,
    );
  });

  test("switch_relays keeps an app not enabled yet on its relays", () async {
    final (:bunker, :app, :appPrivateKey) = await startBunkerWithApp(
      isEnabled: false,
    );

    final response = await sendRawNip46Request(
      appPrivateKey: appPrivateKey,
      bunkerPubkey: app.nip46.bunkerPubkey,
      method: "switch_relays",
      params: [],
    );
    expect(jsonDecode(response!["result"]), equals(relayUrls));
  });

  test("A logout is acked, then the app and its key are removed", () async {
    final (:bunker, :app, :appPrivateKey) = await startBunkerWithApp(
      isEnabled: false,
    );
    final processedRequests = <AnsweredRequest>[];
    bunker.processedRequestsStream.listen(processedRequests.add);

    final response = await sendRawNip46Request(
      appPrivateKey: appPrivateKey,
      bunkerPubkey: app.nip46.bunkerPubkey,
      method: "logout",
      params: [],
    );
    expect(response?["result"], equals("ack"));

    await waitUntil(
      () => processedRequests.isNotEmpty,
      "The logout was never processed",
    );
    final (:request, :decision) = processedRequests.single;
    expect(request.command, equals(Nip46Commands.logout));
    expect(decision, equals(RequestDecision.noPermissionNeeded));
    expect(bunker.apps, isEmpty);
    expect(bunker.privateKeys, hasLength(1));
  });

  test("The requests of unknown apps are dropped before decrypting", () async {
    final signerFactory = SpySignerFactory();
    final (:bunker, :app, :appPrivateKey) = await startBunkerWithApp(
      signerFactory: signerFactory,
    );

    final stranger = await sendRawNip46Request(
      appPrivateKey: Bip340.generateKeyPair().privateKey,
      bunkerPubkey: app.nip46.bunkerPubkey,
      method: "ping",
      params: [],
      timeout: const Duration(milliseconds: 500),
    );
    expect(stranger, isNull);
    expect(signerFactory.decryptions, isZero);

    final known = await sendRawNip46Request(
      appPrivateKey: appPrivateKey,
      bunkerPubkey: app.nip46.bunkerPubkey,
      method: "ping",
      params: [],
    );
    expect(known?["result"], equals("pong"));
    expect(signerFactory.decryptions, equals(1));
  });

  test("A param sent as a JSON object is read as its JSON", () async {
    final (:bunker, :app, :appPrivateKey) = await startBunkerWithApp();

    final response = await sendRawNip46Request(
      appPrivateKey: appPrivateKey,
      bunkerPubkey: app.nip46.bunkerPubkey,
      method: "sign_event",
      params: [
        {"kind": 1, "content": "Hello", "tags": [], "created_at": 1700000000},
      ],
    );
    expect(jsonDecode(response!["result"])["content"], equals("Hello"));
  });

  test(
    "A request older than a few minutes that a relay kept is skipped",
    () async {
      final userKeyPair = Bip340.generateKeyPair();
      final bunkerKeyPair = Bip340.generateKeyPair();
      final appKeyPair = Bip340.generateKeyPair();

      final bunker = createBunker(
        apps: [
          trustedApp(
            appPubkey: appKeyPair.publicKey,
            bunkerPubkey: bunkerKeyPair.publicKey,
            userPubkey: userKeyPair.publicKey,
          ),
        ],
        privateKeys: [userKeyPair.privateKey, bunkerKeyPair.privateKey],
      );
      final processedRequests = <AnsweredRequest>[];
      bunker.processedRequestsStream.listen(processedRequests.add);

      for (final relay in mockRelays) {
        relay.keepsEphemeralEvents = true;
      }
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      for (final (id, createdAt) in [("old", now - 3600), ("recent", now)]) {
        final request = await nip46RequestEvent(
          appPrivateKey: appKeyPair.privateKey,
          bunkerPubkey: bunkerKeyPair.publicKey,
          id: id,
          method: "ping",
          params: [],
          createdAt: createdAt,
        );
        await rawPublishes.publish(request, relays: rawRelays()).done;
      }

      bunker.start();
      await waitUntil(
        () => processedRequests.isNotEmpty,
        "The recent request was never replayed",
      );
      await Future.delayed(const Duration(milliseconds: 300));
      expect(
        processedRequests.map((answered) => answered.request.id),
        equals(["recent"]),
      );
    },
  );

  test("A bunker url app takes its client metadata", () async {
    final userKeyPair = Bip340.generateKeyPair();
    final bunker = createBunker(privateKeys: [userKeyPair.privateKey]);

    App? connectedApp;
    final bunkerUrl = Uri.parse(
      bunker.getBunkerUrl(
        userPubkey: userKeyPair.publicKey,
        onConnected: (app) => connectedApp = app,
      ),
    );
    await waitForListening(bunkerUrl.host);

    final response = await sendRawNip46Request(
      appPrivateKey: Bip340.generateKeyPair().privateKey,
      bunkerPubkey: bunkerUrl.host,
      method: "connect",
      params: [
        bunkerUrl.host,
        bunkerUrl.queryParameters["secret"]!,
        "",
        jsonEncode({
          "name": "Raw client",
          "url": "https://raw.example.com",
          "image": "https://raw.example.com/icon.png",
        }),
      ],
    );
    expect(response?["result"], equals("ack"));
    expect(connectedApp?.name, equals("Raw client"));
    expect(connectedApp?.url, equals("https://raw.example.com"));
    expect(connectedApp?.image, equals("https://raw.example.com/icon.png"));
  });

  test("A bunker url app takes the permissions of its connect", () async {
    final userKeyPair = Bip340.generateKeyPair();
    final bunker = createBunker(privateKeys: [userKeyPair.privateKey]);

    App? connectedApp;
    final bunkerUrl = bunker.getBunkerUrl(
      userPubkey: userKeyPair.publicKey,
      requestedRule: (permission) =>
          Rule.fromPermission(permission, action: RuleAction.ask),
      onConnected: (app) => connectedApp = app,
    );
    await waitForListening(Uri.parse(bunkerUrl).host);

    await bunkers.connectWithBunkerUrl(
      bunkerUrl,
      clientMetadata: const Nip46ClientMetadata(
        perms: ['sign_event:1', 'nip44_decrypt', 'get_public_key'],
      ),
    );

    expect(
      connectedApp?.rules.map((rule) => (rule.method, rule.kind, rule.action)),
      unorderedEquals([
        ('sign_event', 1, RuleAction.ask),
        ('nip44_decrypt', null, RuleAction.ask),
        ('get_public_key', null, RuleAction.ask),
        ('connect', null, RuleAction.allow),
        ('ping', null, RuleAction.allow),
      ]),
    );
  });

  test(
    "A nostrconnect app takes the name, url and image of its link",
    () async {
      final userKeyPair = Bip340.generateKeyPair();
      final bunker = createBunker(privateKeys: [userKeyPair.privateKey]);

      final relayParams = relayUrls.map((url) => "relay=$url").join("&");
      final app = await bunker.connectApp(
        userPubkey: userKeyPair.publicKey,
        nostrConnect: NostrConnectUrl.fromUrl(
          "nostrconnect://${Bip340.generateKeyPair().publicKey}?$relayParams"
          "&secret=abc&name=Nmail&url=https%3A%2F%2Fapp.nostrmail.org"
          "&image=https%3A%2F%2Fapp.nostrmail.org%2Ficon.png",
        ),
      );
      expect(app.name, equals("Nmail"));
      expect(app.url, equals("https://app.nostrmail.org"));
      expect(app.image, equals("https://app.nostrmail.org/icon.png"));
    },
  );

  test("A nostrconnect link with empty metadata gives none", () {
    final nostrConnect = NostrConnectUrl.fromUrl(
      "nostrconnect://${"a" * 64}?relay=wss://relay.example.com&secret=abc"
      "&name=&url=%20&image=",
    );
    expect(nostrConnect.name, isNull);
    expect(nostrConnect.url, isNull);
    expect(nostrConnect.image, isNull);
  });

  test("An app keeps its url and image when changed and saved", () {
    final app = nip46App(
      appPubkey: "a" * 64,
      bunkerPubkey: "b" * 64,
      userPubkey: "c" * 64,
      url: "https://app.example.com",
      image: "https://app.example.com/icon.png",
      relays: ["wss://relay.example.com"],
    ).copyWith(name: "Renamed");

    final saved = App.fromJson(
      jsonDecode(jsonEncode(app.toJson())) as Map<String, dynamic>,
    );
    expect(saved.url, equals("https://app.example.com"));
    expect(saved.image, equals("https://app.example.com/icon.png"));
  });

  test("A nostrconnect app only gets the permissions it is given", () async {
    final userKeyPair = Bip340.generateKeyPair();
    final clientKeyPair = Bip340.generateKeyPair();
    final bunker = createBunker(privateKeys: [userKeyPair.privateKey]);

    final relayParams = relayUrls.map((url) => "relay=$url").join("&");
    final nostrConnect = NostrConnectUrl.fromUrl(
      "nostrconnect://${clientKeyPair.publicKey}?$relayParams&secret=abc"
      "&perms=sign_event,nip44_decrypt",
    );
    expect(
      nostrConnect.requestedPermissions,
      equals(["sign_event", "nip44_decrypt"]),
    );

    final app = await bunker.connectApp(
      userPubkey: userKeyPair.publicKey,
      nostrConnect: nostrConnect,
      rules: [Rule.fromPermission("sign_event:1")],
      enableApp: true,
    );
    expect(app.rules, [
      Rule(method: "sign_event", kind: 1),
      Rule(method: "connect"),
      Rule(method: "get_public_key"),
      Rule(method: "ping"),
    ]);
    expect(app.decide(signEventRequest(kind: 1))?.isAllowed, isTrue);
    expect(app.decide(signEventRequest(kind: 4)), isNull);
    expect(app.decide(request("nip44_decrypt", params: ["p", "x"])), isNull);
  });

  test("A stopped bunker answers a new app only once started", () async {
    final userKeyPair = Bip340.generateKeyPair();
    final clientKeyPair = Bip340.generateKeyPair();
    final bunker = createBunker(privateKeys: [userKeyPair.privateKey]);

    final relayParams = relayUrls.map((url) => "relay=$url").join("&");
    final app = await bunker.connectApp(
      userPubkey: userKeyPair.publicKey,
      nostrConnect: NostrConnectUrl.fromUrl(
        "nostrconnect://${clientKeyPair.publicKey}?$relayParams&secret=abc",
      ),
      enableApp: true,
    );
    expect(bunker.isStarted, isFalse);

    Future<Map<String, dynamic>?> ping() => sendRawNip46Request(
      appPrivateKey: clientKeyPair.privateKey,
      bunkerPubkey: app.nip46.bunkerPubkey,
      method: "ping",
      params: [],
      timeout: const Duration(milliseconds: 500),
    );
    expect(await ping(), isNull);

    bunker.start();
    await waitForListening(app.nip46.bunkerPubkey);
    expect((await ping())?["result"], equals("pong"));
  });

  test("An account can be a signer that keeps its key", () async {
    final userSigner = SpySigner(
      const Bip340SignerFactory().createWithNewKeyPair(),
    );
    final bunkerKeyPair = Bip340.generateKeyPair();
    final appKeyPair = Bip340.generateKeyPair();

    final bunker = createBunker(
      signers: [userSigner],
      privateKeys: [bunkerKeyPair.privateKey],
      apps: [
        trustedApp(
          appPubkey: appKeyPair.publicKey,
          bunkerPubkey: bunkerKeyPair.publicKey,
          userPubkey: userSigner.publicKey,
        ),
      ],
    );
    expect(bunker.privateKeys, equals([bunkerKeyPair.privateKey]));
    expect(() => bunker.addSigner(userSigner), throwsArgumentError);

    bunker.start();
    await waitForListening(bunkerKeyPair.publicKey);

    Future<Map<String, dynamic>?> send(String method, List<Object?> params) =>
        sendRawNip46Request(
          appPrivateKey: appKeyPair.privateKey,
          bunkerPubkey: bunkerKeyPair.publicKey,
          method: method,
          params: params,
        );

    final signed = await send("sign_event", [
      jsonEncode({"kind": 1, "content": "", "tags": [], "created_at": 0}),
    ]);
    expect(
      jsonDecode(signed!["result"])["pubkey"],
      equals(userSigner.publicKey),
    );

    bunker.removePrivateKey(userSigner.publicKey);
    expect((await send("get_public_key", []))?["result"], userSigner.publicKey);

    expect(bunker.removeSigner(userSigner.publicKey), same(userSigner));
    expect((await send("get_public_key", []))?["error"], isA<String>());

    await bunker.dispose();
    expect(userSigner.isDisposed, isFalse);
  });

  test("A decryption is previewed with a key of the bunker only", () async {
    const factory = Bip340SignerFactory();
    final userKeyPair = Bip340.generateKeyPair();
    var externalDecryptions = 0;
    final externalSigner = SpySigner(
      factory.createWithNewKeyPair(),
      onDecrypt: () => externalDecryptions++,
    );
    final friend = factory.createWithNewKeyPair();
    final bunker = createBunker(
      privateKeys: [userKeyPair.privateKey],
      signers: [externalSigner],
      apps: [
        trustedApp(
          appPubkey: "app",
          bunkerPubkey: "bunker",
          userPubkey: userKeyPair.publicKey,
        ),
        trustedApp(
          appPubkey: "external",
          bunkerPubkey: "bunker",
          userPubkey: externalSigner.publicKey,
        ),
      ],
    );

    Future<String> encryptFor(String pubkey) =>
        friend.encryptNip44(plaintext: "hello", recipientPubkey: pubkey);
    AppRequest decrypt(String ciphertext, {String appPubkey = "app"}) =>
        nip46Request(
          id: generateSecret(),
          command: Nip46Commands.nip44Decrypt,
          params: [friend.publicKey, ciphertext],
          appPubkey: appPubkey,
        );

    final ciphertext = await encryptFor(userKeyPair.publicKey);
    expect(await bunker.previewDecryption(decrypt(ciphertext)), "hello");
    await expectLater(
      bunker.previewDecryption(decrypt("not a ciphertext")),
      throwsA(anything),
    );
    expect(
      await bunker.previewDecryption(
        request("nip44_encrypt", params: [friend.publicKey, "hello"]),
      ),
      isNull,
    );

    final externalCiphertext = await encryptFor(externalSigner.publicKey);
    expect(
      await bunker.previewDecryption(
        decrypt(externalCiphertext, appPubkey: "external"),
      ),
      isNull,
    );
    expect(externalDecryptions, 0);
  });

  test("An account reads what it encrypted for itself, with NIP-44 or NIP-04, "
      "with a key of the bunker only", () async {
    const factory = Bip340SignerFactory();
    final userKeyPair = Bip340.generateKeyPair();
    final user = factory.create(userKeyPair.privateKey);
    var externalDecryptions = 0;
    final externalSigner = SpySigner(
      factory.createWithNewKeyPair(),
      onDecrypt: () => externalDecryptions++,
    );
    final bunker = createBunker(
      privateKeys: [userKeyPair.privateKey],
      signers: [externalSigner],
    );

    final nip44 = await user.encryptNip44(
      plaintext: "hello",
      recipientPubkey: user.publicKey,
    );
    // ignore: deprecated_member_use
    final nip04 = await user.encryptNip04(
      plaintext: "hi",
      recipientPubkey: user.publicKey,
    );
    expect(await bunker.decryptForSelf(user.publicKey, nip44), "hello");
    expect(await bunker.decryptForSelf(user.publicKey, nip04), "hi");
    await expectLater(
      bunker.decryptForSelf(user.publicKey, "not a ciphertext"),
      throwsA(anything),
    );
    expect(
      await bunker.decryptForSelf(
        externalSigner.publicKey,
        await externalSigner.encryptNip44(
          plaintext: "hello",
          recipientPubkey: externalSigner.publicKey,
        ),
      ),
      isNull,
    );
    expect(externalDecryptions, 0);
    expect(
      await bunker.decryptForSelf(factory.generateKeyPair().publicKey, nip44),
      isNull,
    );
  });

  test("An app moves to new relays on its switch_relays", () async {
    final (:bunker, :app, :appPrivateKey) = await startBunkerWithApp(
      on: [mockRelays[0]],
    );
    final moved = [relayUrls[1]];
    bunker.updateApp(app.withNip46(relays: moved));
    expect(bunker.apps.single.nip46.previousRelays, equals([relayUrls[0]]));
    await waitForListening(app.nip46.bunkerPubkey);

    Future<Map<String, dynamic>?> send(String method, String relay) =>
        sendRawNip46Request(
          appPrivateKey: appPrivateKey,
          bunkerPubkey: app.nip46.bunkerPubkey,
          method: method,
          params: [],
          onRelays: [relay],
          timeout: const Duration(milliseconds: 500),
        );

    expect((await send("ping", relayUrls[0]))?["result"], equals("pong"));
    final switched = await send("switch_relays", relayUrls[0]);
    expect(jsonDecode(switched!["result"]), equals(moved));

    await waitUntil(
      () => !mockRelays[0].activeFilters.any(
        (filter) => filter.pTags?.contains(app.nip46.bunkerPubkey) ?? false,
      ),
      "The bunker kept listening to the previous relays",
    );
    expect(bunker.apps.single.nip46.previousRelays, isEmpty);
    expect((await send("ping", relayUrls[1]))?["result"], equals("pong"));
    expect(await send("ping", relayUrls[0]), isNull);
  });

  test("The previous relays add up until the app switches", () {
    final app = nip46App(
      appPubkey: Bip340.generateKeyPair().publicKey,
      bunkerPubkey: Bip340.generateKeyPair().publicKey,
      userPubkey: Bip340.generateKeyPair().publicKey,
      relays: ["wss://a.example.com"],
    );
    final bunker = createBunker(apps: [app]);

    bunker.updateApp(app.withNip46(relays: ["wss://b.example.com"]));
    bunker.updateApp(app.withNip46(relays: ["wss://c.example.com"]));
    bunker.updateApp(bunker.apps.single.copyWith(name: "Renamed"));

    expect(
      bunker.apps.single.nip46.previousRelays,
      unorderedEquals(["wss://a.example.com", "wss://b.example.com"]),
    );
  });

  test("An app is saved as it was before it had a connection", () {
    final saved = {
      "appPubkey": "a" * 64,
      "bunkerPubkey": "b" * 64,
      "userPubkey": "c" * 64,
      "name": "App",
      "url": "https://app.example.com",
      "image": "https://app.example.com/icon.png",
      "relays": ["wss://new.example.com"],
      "previousRelays": ["wss://old.example.com"],
      "rules": [Rule(method: "ping").toJson()],
      "isEnabled": true,
      "removeClientTag": true,
      "listenOnUserPubkey": true,
    };

    final app = App.fromJson(saved);

    expect(app.id, "${"a" * 64}-${"b" * 64}");
    expect(app.toJson(), saved);
  });

  test("The previous relays of an app are saved", () {
    final app = nip46App(
      appPubkey: "a" * 64,
      bunkerPubkey: "b" * 64,
      userPubkey: "c" * 64,
      relays: ["wss://new.example.com"],
      previousRelays: ["wss://old.example.com"],
    );

    final saved = jsonDecode(jsonEncode(app.toJson())) as Map<String, dynamic>;
    expect(
      App.fromJson(saved).nip46.previousRelays,
      equals(["wss://old.example.com"]),
    );
    expect(
      App.fromJson(saved..remove("previousRelays")).nip46.previousRelays,
      isEmpty,
    );
  });
  test(
    "A rule keeps its end, its quota and the rule it replaced when saved",
    () {
      final rule = Rule(
        method: "sign_event",
        kind: 1,
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        quota: (count: 20, period: QuotaPeriod.hour),
        replaced: Rule(method: "sign_event", kind: 1, action: RuleAction.ask),
      );
      final saved =
          jsonDecode(jsonEncode(rule.toJson())) as Map<String, dynamic>;
      expect(Rule.fromJson(saved), rule);
    },
  );

  test("An expired rule gives way to the rule it replaced", () {
    final now = DateTime(2026, 12, 6, 12);
    final ask = Rule(method: "sign_event", kind: 1, action: RuleAction.ask);
    final app = trustedApp(
      appPubkey: "app",
      bunkerPubkey: "bunker",
      userPubkey: "user",
      rules: [
        Rule(method: "sign_event"),
        Rule(
          method: "sign_event",
          kind: 1,
          expiresAt: now.add(const Duration(hours: 1)),
          replaced: ask,
        ),
        Rule(
          method: "sign_event",
          kind: 7,
          action: RuleAction.reject,
          expiresAt: now,
        ),
      ],
      allowEverything: false,
    );

    expect(app.decide(signEventRequest(kind: 1), time: now)?.isAllowed, isTrue);
    final later = now.add(const Duration(hours: 1));
    expect(app.decidingRule(signEventRequest(kind: 1), time: later), ask);
    expect(app.decide(signEventRequest(kind: 1), time: later), isNull);
    // with no rule to come back, the broader rule decides
    expect(app.decide(signEventRequest(kind: 7), time: now)?.isAllowed, isTrue);
  });

  test("A rule with an end gives back the rule it took the place of", () {
    final ask = Rule(method: "sign_event", kind: 5, action: RuleAction.ask);
    final anyKind = Rule(method: "sign_event");
    final app = nip46App(
      appPubkey: "app",
      bunkerPubkey: "bunker",
      userPubkey: "user",
      relays: relayUrls,
      rules: [anyKind, ask],
    );
    final bunker = createBunker(apps: [app]);
    final end = DateTime.now().add(const Duration(hours: 1));
    final forAnHour = Rule(method: "sign_event", kind: 5, expiresAt: end);

    bunker.setRule(app: app, rule: forAnHour);
    expect(bunker.apps.single.rules, [anyKind, forAnHour.withReplaced(ask)]);

    final forADay = Rule(
      method: "sign_event",
      kind: 5,
      expiresAt: end.add(const Duration(days: 1)),
    );
    bunker.setRule(app: app, rule: forADay, replacing: forAnHour);
    expect(bunker.apps.single.rules, [anyKind, forADay.withReplaced(ask)]);

    bunker.removeRule(app: app, rule: forADay);
    expect(bunker.apps.single.rules, [anyKind, ask]);

    // a rule without an end takes its place for good
    bunker.setRule(app: app, rule: forAnHour);
    final allow = Rule(method: "sign_event", kind: 5);
    bunker.setRule(app: app, rule: allow, replacing: forAnHour);
    expect(bunker.apps.single.rules, [anyKind, allow]);

    // an edited rule given an end does not come back after it
    final kind1 = Rule(method: "sign_event", kind: 1);
    bunker.setRule(app: app, rule: kind1);
    final kind1ForAnHour = Rule(method: "sign_event", kind: 1, expiresAt: end);
    bunker.setRule(app: app, rule: kind1ForAnHour, replacing: kind1);
    expect(bunker.apps.single.rules.last, kind1ForAnHour);
    bunker.removeRule(app: app, rule: kind1ForAnHour);

    // a rule edited into other conditions gives back the rule it replaced
    bunker.setRule(app: app, rule: ask);
    bunker.setRule(app: app, rule: forAnHour);
    final anyKindForAnHour = Rule(method: "sign_event", expiresAt: end);
    bunker.setRule(app: app, rule: anyKindForAnHour, replacing: forAnHour);
    expect(bunker.apps.single.rules, [
      anyKindForAnHour.withReplaced(anyKind),
      ask,
    ]);
  });

  test("The bunker gives back the replaced rule once the end passes", () async {
    final ask = Rule(method: "sign_event", kind: 1, action: RuleAction.ask);
    final app = nip46App(
      appPubkey: "app",
      bunkerPubkey: "bunker",
      userPubkey: "user",
      relays: relayUrls,
      rules: [ask],
    );
    final bunker = createBunker(apps: [app]);
    bunker.setRule(
      app: app,
      rule: Rule(
        method: "sign_event",
        kind: 1,
        expiresAt: DateTime.now().add(const Duration(milliseconds: 200)),
      ),
    );
    var changes = 0;
    bunker.changes.listen((_) => changes++);

    await waitUntil(
      () => bunker.apps.single.rules.single == ask,
      "The rule never expired",
    );
    await pumpEventQueue();
    expect(changes, 1);

    final expired = createBunker(
      apps: [
        app.copyWith(
          rules: [
            Rule(method: "ping", expiresAt: DateTime(2026)),
            Rule(
              method: "sign_event",
              expiresAt: DateTime(2026),
              replaced: ask,
            ),
          ],
        ),
      ],
    );
    await waitUntil(
      () => expired.apps.single.rules.length == 1,
      "The rules that expired while stopped were kept",
    );
    expect(expired.apps.single.rules, [ask]);
  });

  test("Beyond its quota, a rule leaves the requests to the user", () async {
    var now = DateTime(2026, 12, 6, 12);
    final rule = Rule(
      method: "sign_event",
      kind: 1,
      quota: (count: 2, period: QuotaPeriod.minute),
    );
    final app = nip46App(
      appPubkey: "app",
      bunkerPubkey: "bunker",
      userPubkey: "user",
      relays: relayUrls,
      rules: [rule],
      isEnabled: true,
    );
    final bunker = createBunker(apps: [app], clock: () => now);

    final answered = await Future.wait([
      for (var i = 0; i < 3; i++)
        bunker.answerAsDecided(signEventRequest(kind: 1)),
    ]);
    expect(answered, [true, true, false]);
    expect(bunker.ruleUses(app, rule), 2);
    expect(bunker.reachedQuota(app, rule), isTrue);
    expect(bunker.decide(signEventRequest(kind: 1)), isNull);
    // the app still decides it, without the quotas the bunker keeps
    expect(app.decide(signEventRequest(kind: 1), time: now)?.isAllowed, isTrue);

    now = now.add(const Duration(minutes: 1));
    expect(bunker.ruleUses(app, rule), 0);
    expect(await bunker.answerAsDecided(signEventRequest(kind: 1)), isTrue);

    bunker.restoreRuleUses(app, rule, [now]);
    expect(bunker.ruleUses(app, rule), 2);
    expect(await bunker.answerAsDecided(signEventRequest(kind: 1)), isFalse);
  });

  test("Trying a shorter quota forgets no use of the rule", () {
    final now = DateTime(2026, 12, 6, 12);
    Rule limited(QuotaPeriod period) =>
        Rule(method: "sign_event", kind: 1, quota: (count: 2, period: period));
    final app = nip46App(
      appPubkey: "app",
      bunkerPubkey: "bunker",
      userPubkey: "user",
      relays: relayUrls,
      rules: [limited(QuotaPeriod.hour)],
      isEnabled: true,
    );
    final bunker = createBunker(apps: [app], clock: () => now);
    bunker.restoreRuleUses(app, app.rules.single, [
      now.subtract(const Duration(minutes: 30)),
    ]);

    expect(bunker.ruleUses(app, limited(QuotaPeriod.minute)), 0);
    expect(bunker.ruleUses(app, limited(QuotaPeriod.hour)), 1);
  });
}

/// A request of [method] that the bunker did not answer yet.
AppRequest request(String method, {List<String> params = const []}) =>
    nip46Request(
      id: generateSecret(),
      command: Nip46Commands.fromMethod(method)!,
      params: params,
    );

AppRequest signEventRequest({
  required int kind,
  List<List<String>> tags = const [],
  String? content,
}) => request(
  "sign_event",
  params: [
    jsonEncode({"kind": kind, "tags": tags, "content": ?content}),
  ],
);
