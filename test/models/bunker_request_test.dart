import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/models/bunker_request.dart';

import '../helpers/fixtures.dart';

void main() {
  group('BunkerRequest', () {
    test('defaults to pending and to the current date', () {
      final before = DateTime.now();
      final request = BunkerRequest(originalRequest: nip46Request(id: 'r1'));

      expect(request.status, BunkerRequestStatus.pending);
      expect(request.date.isBefore(before), isFalse);
      expect(request.date.isAfter(DateTime.now()), isFalse);
    });

    test('survives a JSON round trip', () {
      final original = BunkerRequest(
        originalRequest: nip46Request(
          id: 'r1',
          appPubkey: 'app1',
          bunkerPubkey: 'bunker1',
          command: Nip46Commands.signEvent,
          params: ['{"kind":1,"content":"hello"}'],
          useNip44: false,
          raw: '{"id":"r1","method":"sign_event","params":["{}"]}',
        ),
        date: DateTime(2026, 10, 17, 12, 30, 45, 123),
        status: BunkerRequestStatus.blocked,
      );

      final decoded = BunkerRequest.fromJson(
        jsonDecode(jsonEncode(original.toJson())),
      );

      expect(decoded.date, original.date);
      expect(decoded.status, BunkerRequestStatus.blocked);
      expect(decoded.originalRequest.id, 'r1');
      expect(decoded.originalRequest.command, Nip46Commands.signEvent);
      expect(decoded.originalRequest.params, ['{"kind":1,"content":"hello"}']);
      expect(decoded.originalRequest.nip46.appPubkey, 'app1');
      expect(decoded.originalRequest.nip46.bunkerPubkey, 'bunker1');
      expect(decoded.originalRequest.nip46.useNip44, isFalse);
      expect(decoded.originalRequest.commandString, 'sign_event:1');
      expect(
        decoded.originalRequest.raw,
        '{"id":"r1","method":"sign_event","params":["{}"]}',
      );
    });

    group('keeps its params once, in the raw message', () {
      final event = jsonEncode({
        'kind': 1,
        'content': 'hello',
        'tags': [
          ['t', 'nostr'],
          ['client', 'Some client'],
        ],
      });
      AppRequest sign(Object sent, {String? signed}) => nip46Request(
        id: 'r1',
        command: Nip46Commands.signEvent,
        params: [signed ?? (sent is String ? sent : jsonEncode(sent))],
        raw: jsonEncode({
          'id': 'r1',
          'method': 'sign_event',
          'params': [sent],
        }),
      );
      final sent = sign(event);
      final requests = {
        'as sent': sent,
        'sent as an object': sign(jsonDecode(event) as Object),
        'without its client tag': sent.withoutClientTag(),
        'without params': nip46Request(id: 'r1', raw: '{"method":"ping"}'),
      };

      for (final MapEntry(key: name, value: request) in requests.entries) {
        test(name, () {
          final json = jsonDecode(jsonEncode(request.toJson()));
          expect(json, isNot(contains('params')));

          final decoded = AppRequest.fromJson(json);
          expect(decoded.params, request.params);
          expect(decoded.raw, request.raw);
        });
      }

      test('but not when that message does not hold them', () {
        for (final request in [
          sign(event, signed: '{"kind":1,"content":"other"}'),
          nip46Request(id: 'r1', params: const ['a'], raw: 'unreadable'),
          nip46Request(id: 'r1', params: const ['a']),
        ]) {
          final json = jsonDecode(jsonEncode(request.toJson()));
          expect(AppRequest.fromJson(json).params, request.params);
        }
      });

      test('and reads those saved along with it', () {
        final json = sent.toJson()..['params'] = sent.params;
        expect(AppRequest.fromJson(json).params, sent.params);
      });
    });

    test('is saved as it was before it had an origin', () {
      final saved = {
        'originalRequest': {
          'id': 'r1',
          'command': 'ping',
          'params': <String>[],
          'appPubkey': 'app1',
          'bunkerPubkey': 'user1',
          'useNip44': false,
        },
        'appId': 'app1-bunker1',
        'date': '2026-10-17T12:30:45.123',
        'status': 'pending',
      };

      final request = BunkerRequest.fromJson(saved);

      expect(request.toJson(), saved);
      expect(
        request.key,
        sha256.convert(utf8.encode('["app1","user1","r1"]')).toString(),
      );
    });

    test('keeps the app it came to', () {
      final original = BunkerRequest(
        originalRequest: nip46Request(
          id: 'r1',
          bunkerPubkey: 'user1',
          appId: Nip46Connection.idOf('app', 'bunker1'),
        ),
      );

      final decoded = BunkerRequest.fromJson(
        jsonDecode(jsonEncode(original.toJson())),
      );

      expect(decoded.appId, Nip46Connection.idOf('app', 'bunker1'));
    });

    test('finds the app of a request saved before the log kept it', () {
      final listening = nip46App(
        appPubkey: 'app',
        bunkerPubkey: 'bunker1',
        userPubkey: 'user1',
        relays: const [],
        listenOnUserPubkey: true,
      );
      final json = BunkerRequest(
        originalRequest: nip46Request(id: 'r1', bunkerPubkey: 'user1'),
      ).toJson()..remove('appId');

      expect(
        BunkerRequest.fromJson(json).appId,
        Nip46Connection.idOf('app', 'user1'),
      );
      expect(
        BunkerRequest.fromJson(json, apps: [listening]).appId,
        listening.id,
      );
    });

    test('reads a request saved before the raw message was kept', () {
      final json = bunkerRequest(id: 'r1').toJson();
      expect(json['originalRequest'], isNot(contains('raw')));
      expect(BunkerRequest.fromJson(json).originalRequest.raw, isNull);
    });

    test('keeps who answered it and when', () {
      for (final decision in [
        RequestDecision.user,
        RequestDecision.noPermissionNeeded,
        RequestDecision.appDisabled,
        const RequestDecision.permission('sign_event'),
        const RequestDecision.authorisationMode(
          AuthorisationMode.allowCommonRequests,
        ),
      ]) {
        final original =
            bunkerRequest(id: 'r1', status: BunkerRequestStatus.processed)
              ..decision = decision
              ..answeredAt = DateTime(2026, 12, 5, 9, 30);

        final decoded = BunkerRequest.fromJson(
          jsonDecode(jsonEncode(original.toJson())),
        );

        expect(decoded.decision, decision);
        expect(decoded.answeredAt, original.answeredAt);
      }
    });

    test('reads a request answered before the decision was kept', () {
      final json = bunkerRequest(
        id: 'r1',
        status: BunkerRequestStatus.processed,
      ).toJson();
      expect(json, isNot(contains('decision')));

      final decoded = BunkerRequest.fromJson(json);
      expect(decoded.decision, isNull);
      expect(decoded.answeredAt, isNull);
    });

    test('keeps the version it replaced, or that there was none', () {
      final version = Nip01Event(
        pubkey: 'user1',
        kind: 3,
        tags: const [
          ['p', 'bob'],
        ],
        content: '',
        createdAt: 1600000000,
        sig: 'sig',
      );
      BunkerRequest roundTrip(EventLookup? replaced) => BunkerRequest.fromJson(
        jsonDecode(
          jsonEncode((bunkerRequest(id: 'r1')..replaced = replaced).toJson()),
        ),
      );

      final found = roundTrip(EventFound(version)).replaced;
      expect(found, isA<EventFound>());
      final event = (found as EventFound).event;
      expect(event.id, version.id);
      expect(event.tags, version.tags);
      expect(event.createdAt, version.createdAt);
      expect(event.sig, 'sig');

      expect(roundTrip(const EventNotFound()).replaced, isA<EventNotFound>());
      expect(roundTrip(null).replaced, isNull);
      expect(bunkerRequest(id: 'r1').toJson(), isNot(contains('replaced')));
    });

    test('stores the status by name', () {
      for (final status in BunkerRequestStatus.values) {
        final json = bunkerRequest(id: 'r1', status: status).toJson();
        expect(json['status'], status.name);
        expect(BunkerRequest.fromJson(json).status, status);
      }
    });

    group('expires', () {
      final date = DateTime(2026, 12, 13, 13, 15);
      final lifetime = BunkerRequest.nip46Lifetime;

      test('once a NIP-46 app has waited its lifetime', () {
        final request = bunkerRequest(id: 'r1', date: date);

        expect(request.expiresAt, date.add(lifetime));
        expect(
          request.isExpiredAt(date.add(lifetime - Duration(seconds: 1))),
          isFalse,
        );
        expect(request.isExpiredAt(date.add(lifetime)), isTrue);
      });

      test('only while pending', () {
        for (final status in [
          BunkerRequestStatus.blocked,
          BunkerRequestStatus.processed,
          BunkerRequestStatus.failed,
        ]) {
          final request = bunkerRequest(id: 'r1', date: date, status: status);
          expect(request.expiresAt, isNull, reason: status.name);
          expect(request.isExpiredAt(date.add(lifetime * 10)), isFalse);
        }
      });

      test('never for a NIP-55 app, which cancels its requests', () {
        final request = BunkerRequest(
          originalRequest: AppRequest(
            id: 'r1',
            appId: 'android',
            origin: const Nip55Origin(),
            command: Nip46Commands.ping,
            params: const [],
          ),
          date: date,
        );

        expect(request.expiresAt, isNull);
        expect(request.isExpiredAt(date.add(lifetime * 10)), isFalse);
      });
    });
  });

  group('otherParty', () {
    final pubkey = 'ab' * 32;

    test('is the key an encryption or a decryption names', () {
      for (final command in [
        Nip46Commands.nip04Encrypt,
        Nip46Commands.nip04Decrypt,
        Nip46Commands.nip44Encrypt,
        Nip46Commands.nip44Decrypt,
      ]) {
        final request = nip46Request(
          id: 'r1',
          command: command,
          params: [pubkey, 'text'],
        );
        expect(request.otherParty, pubkey, reason: command.method);
      }
    });

    test('is the key of an encryption that no longer keeps its text', () {
      final request = nip46Request(
        id: 'r1',
        command: Nip46Commands.nip44Encrypt,
        params: [pubkey, 'secret'],
      ).withoutText();

      expect(request.otherParty, pubkey);
    });

    test('is null for another method or a key that is not one', () {
      expect(
        nip46Request(
          id: 'r1',
          command: Nip46Commands.signEvent,
          params: [pubkey, 'text'],
        ).otherParty,
        isNull,
      );
      expect(
        nip46Request(
          id: 'r1',
          command: Nip46Commands.nip44Decrypt,
          params: ['npub1nothex', 'text'],
        ).otherParty,
        isNull,
      );
      expect(
        nip46Request(id: 'r1', command: Nip46Commands.nip44Decrypt).otherParty,
        isNull,
      );
    });
  });
}
