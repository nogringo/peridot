import 'dart:convert';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_nip19/dostr_nip19.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/models/bunker_request.dart';

import '../helpers/fixtures.dart';
import 'mocks/spy_signer.dart';

const connection = Nip55Connection(
  package: 'com.example.app',
  certificate: 'c0ffee',
);

void main() {
  late Bunker bunker;
  late KeyPair user;
  late KeyPair friend;
  late List<AppRequest> pending;
  late List<AnsweredRequest> processed;
  late List<AnsweredRequest> blocked;
  late List<FailedRequest> failed;
  late List<AppRequest> abandoned;

  setUp(() {
    bunker = testRepository().bunker;
    addTearDown(bunker.dispose);
    user = Bip340.generateKeyPair();
    friend = Bip340.generateKeyPair();
    bunker.addPrivateKey(user.privateKey);
    bunker.pendingRequestsStream.listen((pending = []).add);
    bunker.processedRequestsStream.listen((processed = []).add);
    bunker.blockedRequestsStream.listen((blocked = []).add);
    bunker.failedRequestsStream.listen((failed = []).add);
    bunker.abandonedRequestsStream.listen((abandoned = []).add);
  });

  App connect({List<Rule> rules = const [], String? name}) =>
      bunker.connectAndroidApp(
        connection: connection,
        userPubkey: user.publicKey,
        name: name,
        rules: rules,
      );

  Nip55Call call(
    String type,
    String payload, {
    Nip55Connection from = connection,
    String? pubkey,
    String? currentUser,
  }) => Nip55Call(
    connection: from,
    type: type,
    payload: payload,
    pubkey: pubkey,
    currentUser: currentUser ?? user.publicKey,
  );

  final note = jsonEncode({
    'kind': 1,
    'content': 'hello',
    'tags': [],
    'created_at': 1700000000,
  });
  final signNote = Rule(method: 'sign_event', kind: 1);

  group('query', () {
    test('signs what a rule allows', () async {
      connect(rules: [signNote]);

      final answer = await bunker.nip55.query(call('sign_event', note));

      final event = Nip01Event.tryFromJson(jsonDecode(answer!.event!))!;
      expect(event.pubkey, user.publicKey);
      expect(event.content, 'hello');
      expect(event.sig, answer.result);
      expect(await Bip340EventVerifier().verify(event), isTrue);
      await pumpEventQueue();
      expect(processed.single.decision, RequestDecision.rule(signNote));
      expect(abandoned, isEmpty);
    });

    test('encrypts and decrypts with the other party', () async {
      connect(
        rules: [
          Rule(method: 'nip44_encrypt'),
          Rule(method: 'nip44_decrypt'),
        ],
      );

      final encrypted = await bunker.nip55.query(
        call('nip44_encrypt', 'hello', pubkey: friend.publicKey),
      );
      final decrypted = await bunker.nip55.query(
        call('nip44_decrypt', encrypted!.result!, pubkey: friend.publicKey),
      );

      expect(decrypted!.result, 'hello');
      expect(decrypted.event, isNull);
    });

    test('leaves to the user what no rule decides', () async {
      connect();

      expect(await bunker.nip55.query(call('sign_event', note)), isNull);

      await pumpEventQueue();
      expect([pending, processed, blocked, abandoned], everyElement(isEmpty));
    });

    test('leaves to the user what is over the quota of a rule', () async {
      connect(
        rules: [
          Rule(
            method: 'sign_event',
            quota: (count: 1, period: QuotaPeriod.hour),
          ),
        ],
      );

      expect(await bunker.nip55.query(call('sign_event', note)), isNotNull);
      expect(await bunker.nip55.query(call('sign_event', note)), isNull);
    });

    test('refuses what a rule rejects, and all from a disabled app', () async {
      final app = connect(
        rules: [
          Rule(method: 'sign_event', action: RuleAction.reject),
          Rule(method: 'nip44_encrypt'),
        ],
      );
      final encrypt = call('nip44_encrypt', 'a', pubkey: friend.publicKey);

      final signed = await bunker.nip55.query(call('sign_event', note));
      bunker.disableApp(app);
      final encrypted = await bunker.nip55.query(encrypt);

      expect(signed!.isRejected, isTrue);
      expect(encrypted!.isRejected, isTrue);
      await pumpEventQueue();
      expect(blocked, hasLength(2));
      expect(processed, isEmpty);
    });

    // without an answer, the app would open Peridot for each of them
    test('refuses what it cannot run', () async {
      connect(
        rules: [
          Rule(method: 'sign_event'),
          Rule(method: 'nip44_decrypt'),
        ],
      );

      for (final broken in [
        call('sign_event', 'not an event'),
        call('nip44_decrypt', 'not a text', pubkey: friend.publicKey),
        call('nip44_decrypt', 'no pubkey'),
      ]) {
        expect((await bunker.nip55.query(broken))!.isRejected, isTrue);
      }
      await pumpEventQueue();
      expect(processed, isEmpty);
    });

    test('never asks a signer that may ask the user', () async {
      final external = SpySignerFactory().createWithNewKeyPair();
      bunker.addSigner(external);
      bunker.connectAndroidApp(
        connection: connection,
        userPubkey: external.publicKey,
        rules: [signNote],
      );
      final sign = call('sign_event', note, currentUser: external.publicKey);

      expect(await bunker.nip55.query(sign), isNull);
      expect((await bunker.nip55.open(sign)!.answer).isRejected, isFalse);
    });
  });

  test('only the app and the account that connected get an answer', () async {
    connect(rules: allowEverythingRules);
    final other = Bip340.generateKeyPair();
    bunker.addPrivateKey(other.privateKey);

    for (final stranger in [
      call(
        'sign_event',
        note,
        from: const Nip55Connection(
          package: 'com.example.app',
          certificate: 'another',
        ),
      ),
      call(
        'sign_event',
        note,
        from: const Nip55Connection(
          package: 'com.example.other',
          certificate: 'c0ffee',
        ),
      ),
      call('sign_event', note, currentUser: other.publicKey),
      call('sign_event', note, currentUser: ''),
    ]) {
      expect(await bunker.nip55.query(stranger), isNull);
      expect(bunker.nip55.open(stranger), isNull);
    }
  });

  test('the account can be an npub', () async {
    connect(rules: [signNote]);

    final answer = await bunker.nip55.query(
      call('sign_event', note, currentUser: Npub(user.publicKey).encode()),
    );

    expect(answer!.isRejected, isFalse);
  });

  test('the commands of a NIP-46 session do nothing', () async {
    connect(rules: allowEverythingRules);

    for (final type in [
      'connect',
      'ping',
      'get_public_key',
      'switch_relays',
      'logout',
      'decrypt_zap_event',
    ]) {
      expect(await bunker.nip55.query(call(type, '')), isNull, reason: type);
      expect(bunker.nip55.open(call(type, '')), isNull, reason: type);
    }
    expect(bunker.apps, hasLength(1));
  });

  group('open', () {
    test('answers at once what a rule decides', () async {
      connect(rules: [signNote]);

      final opened = bunker.nip55.open(call('sign_event', note))!;

      expect((await opened.answer).isRejected, isFalse);
      expect(pending, isEmpty);
    });

    test('waits for the user, who allows or rejects', () async {
      connect();

      final allowed = bunker.nip55.open(call('sign_event', note))!;
      final rejected = bunker.nip55.open(call('sign_event', note))!;
      await pumpEventQueue();
      expect(pending, [allowed.request, rejected.request]);
      // the same call twice is two requests
      expect(allowed.request.key, isNot(rejected.request.key));

      await bunker.processRequest(
        allowed.request,
        decision: RequestDecision.user,
      );
      await bunker.rejectRequest(
        rejected.request,
        decision: RequestDecision.user,
      );

      expect((await allowed.answer).event, contains('hello'));
      expect((await rejected.answer).isRejected, isTrue);
      await pumpEventQueue();
      expect(abandoned, isEmpty);
    });

    test(
      'signs once a request allowed twice, which stays in the log',
      () async {
        connect();
        final opened = bunker.nip55.open(call('sign_event', note))!;

        for (var i = 0; i < 2; i++) {
          await bunker.processRequest(
            opened.request,
            decision: RequestDecision.user,
          );
        }

        await pumpEventQueue();
        expect(processed, hasLength(1));
        expect(abandoned, isEmpty);
      },
    );

    test('signs nothing once the app stopped waiting', () async {
      connect();
      final opened = bunker.nip55.open(call('sign_event', note))!;

      bunker.nip55.cancel(opened.request);
      await bunker.processRequest(
        opened.request,
        decision: RequestDecision.user,
      );

      expect((await opened.answer).isRejected, isTrue);
      await pumpEventQueue();
      expect(processed, isEmpty);
      expect(abandoned, [opened.request]);
    });

    test('refuses a request that fails once allowed', () async {
      connect();
      final opened = bunker.nip55.open(
        call('nip44_decrypt', 'not a text', pubkey: friend.publicKey),
      )!;

      await bunker.processRequest(
        opened.request,
        decision: RequestDecision.user,
      );

      expect((await opened.answer).isRejected, isTrue);
      await pumpEventQueue();
      expect(processed, isEmpty);
      expect(failed.single.request, opened.request);
      expect(failed.single.decision, RequestDecision.user);
      expect(abandoned, isEmpty);
    });

    test('refuses the requests of an app once removed', () async {
      final app = connect();
      final opened = bunker.nip55.open(call('sign_event', note))!;

      bunker.removeApp(app);

      expect((await opened.answer).isRejected, isTrue);
    });

    test('throws on an event it cannot read', () {
      connect();

      expect(
        () => bunker.nip55.open(call('sign_event', 'not an event')),
        throwsFormatException,
      );
    });
  });

  group('connectAndroidApp', () {
    test('keeps the name and the other rules of a known app', () {
      final rejectNotes = Rule(
        method: 'sign_event',
        kind: 1,
        action: RuleAction.reject,
      );
      final encrypt = Rule(method: 'nip44_encrypt');
      final app = connect(name: 'App', rules: [signNote, encrypt]);
      bunker.updateApp(app.copyWith(name: 'Renamed', isEnabled: false));

      final again = connect(name: 'App', rules: [rejectNotes]);

      expect(bunker.apps, [again]);
      expect(again.name, 'Renamed');
      expect(again.isEnabled, isTrue);
      expect(again.rules, [rejectNotes, encrypt]);
    });

    test('gives an app one connection for each account', () {
      final other = Bip340.generateKeyPair();
      bunker.addPrivateKey(other.privateKey);
      final app = connect();

      bunker.connectAndroidApp(
        connection: connection,
        userPubkey: other.publicKey,
      );
      // it would sign as an account the app does not expect
      bunker.updateApp(app.copyWith(userPubkey: friend.publicKey));

      expect(
        [for (final app in bunker.apps) app.userPubkey],
        [user.publicKey, other.publicKey],
      );
    });
  });

  test('an Android app and its requests are saved', () async {
    final app = connect(name: 'App', rules: [signNote]);
    final saved = jsonDecode(jsonEncode(app.toJson()));
    final restored = App.fromJson(saved);
    expect(restored.id, app.id);
    expect(restored.toJson(), app.toJson());

    final opened = bunker.nip55.open(call('sign_event', note))!;
    final request = BunkerRequest(originalRequest: opened.request);
    final decoded = BunkerRequest.fromJson(
      jsonDecode(jsonEncode(request.toJson())),
    );
    expect(decoded.key, request.key);
    expect(decoded.appId, app.id);
    expect(decoded.originalRequest.origin, isA<Nip55Origin>());
    expect(decoded.originalRequest.params, [note]);
  });

  test('nip55Permissions reads the permissions of a login', () {
    expect(
      nip55Permissions(
        jsonEncode([
          {'type': 'sign_event', 'kind': 22242},
          {'type': 'sign_event', 'kind': '1'},
          {'type': 'nip44_decrypt'},
          {'type': 'nip04_decrypt', 'kind': null},
          {'type': 'sign_event', 'kind': 'any'},
          {'kind': 1},
          'sign_event',
        ]),
      ),
      ['sign_event:22242', 'sign_event:1', 'nip44_decrypt', 'nip04_decrypt'],
    );
    for (final nothing in [null, '', 'not json', '{}']) {
      expect(nip55Permissions(nothing), isEmpty);
    }
  });
}
