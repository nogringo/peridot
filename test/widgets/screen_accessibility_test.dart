import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:intl/intl.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/screens/home/destinations/applications_view.dart';
import 'package:peridot/screens/home/home_controller.dart';
import 'package:peridot/screens/home/widgets/waiting_requests_banner.dart';
import 'package:peridot/screens/manage_app/manage_app_controller.dart';
import 'package:peridot/screens/manage_app/manage_app_page.dart';
import 'package:peridot/screens/manage_app/switch_account_dialog.dart';
import 'package:peridot/screens/request/request_page.dart';
import 'package:peridot/screens/request/widgets/event_changes_view.dart';
import 'package:peridot/theme.dart';
import 'package:peridot/utils/proof_of_work.dart';
import 'package:peridot/widgets/details_table.dart';
import 'package:peridot/widgets/not_found_page.dart';
import 'package:peridot/widgets/rule_dialog.dart';
import 'package:peridot/widgets/profile.dart' show shortNpub;
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

final l10n = AppLocalizationsEn();
final firstUser = Bip340.generateKeyPair().publicKey;
final secondUser = Bip340.generateKeyPair().publicKey;

String signEventJson({
  int kind = 30078,
  String content = 'Records read time',
  List<List<String>> tags = const [
    ['d', 'seen_notifications_at'],
  ],
}) => jsonEncode({
  'kind': kind,
  'content': content,
  'tags': tags,
  'created_at': 1796475746,
});

String rawRequest(String json) => jsonEncode({
  'id': 'req1',
  'method': 'sign_event',
  'params': [json],
});

BunkerRequest signEventRequest({
  BunkerRequestStatus status = BunkerRequestStatus.pending,
  String? json,
  bool keepsRaw = true,
}) {
  json ??= signEventJson();
  return bunkerRequest(
    id: 'req1',
    appPubkey: 'app1',
    status: status,
    command: Nip46Commands.signEvent,
    params: [json],
    raw: keepsRaw ? rawRequest(json) : null,
  );
}

late Repository repository;

void main() {
  // Repository's dependencies are `static late final`: set once per file.
  setUp(() async {
    repository = testRepository();
    await repository.open(SqliteAppStorage.inMemory());
    repository.usersPubkeys = {firstUser, secondUser};
    setBunkerApps(repository, [
      app(
        appPubkey: 'app1',
        bunkerPubkey: 'bunker',
        userPubkey: firstUser,
        name: 'Alpha',
      ),
      app(
        appPubkey: 'app2',
        bunkerPubkey: 'bunker',
        userPubkey: firstUser,
        name: 'Beta',
      ),
    ]);
  });

  group('sort buttons', () {
    testWidgets('announce the active sort and its direction', (tester) async {
      final handle = tester.ensureSemantics();
      final controller = HomeController(repository);
      await tester.pumpWidget(
        testApp(
          Scaffold(body: ApplicationsView(controller: controller)),
          repository: repository,
        ),
      );

      SemanticsNode sortButton(String label) =>
          tester.getSemantics(find.widgetWithText(TextButton, label));

      expect(
        sortButton(l10n.sortByName),
        isSemantics(
          isButton: true,
          isSelected: true,
          value: l10n.sortAscending,
        ),
      );
      expect(
        sortButton(l10n.sortByLastUsed),
        isSemantics(isButton: true, isSelected: false, value: ''),
      );

      await tester.tap(find.text(l10n.sortByName));
      await tester.pump();

      expect(
        sortButton(l10n.sortByName),
        isSemantics(isSelected: true, value: l10n.sortDescending),
      );
      handle.dispose();
      await drainMetadataRequests(tester);
    });
  });

  group('request page', () {
    Future<void> pumpRequestPage(
      WidgetTester tester, {
      ThemeData? theme,
      BunkerRequest? request,
      // Tall enough for the ListView to build the details at the bottom.
      Size size = const Size(800, 1400),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final shown = request ?? bunkerRequest(id: 'req1', appPubkey: 'app1');
      await tester.runAsync(() => repository.requestLog.put(shown));
      await tester.pumpWidget(
        testApp(
          RequestPage(requestKey: shown.key),
          theme: theme,
          repository: repository,
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Alpha'), findsOneWidget);
    }

    testWidgets('the app name is a button that names the route', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpRequestPage(tester);

      expect(
        tester.getSemantics(find.text('Alpha')),
        isSemantics(
          label: 'Alpha',
          tooltip: l10n.manageApplication,
          isButton: true,
          isHeader: true,
          isFocusable: true,
          hasTapAction: true,
        ),
      );
      handle.dispose();
      await drainMetadataRequests(tester);
    });

    testWidgets('an unknown request says it was not found', (tester) async {
      await tester.pumpWidget(
        testApp(RequestPage(requestKey: 'missing'), repository: repository),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(tester.takeException(), isNull);
      expect(find.text(l10n.requestNotFound), findsOneWidget);
      expect(find.text(l10n.requestNotFoundMessage), findsOneWidget);
    });

    testWidgets('a request from a deleted app only offers to delete it', (
      tester,
    ) async {
      final orphan = bunkerRequest(id: 'orphan', appPubkey: 'deleted');
      await tester.runAsync(() => repository.requestLog.put(orphan));
      await tester.pumpWidget(
        testApp(RequestPage(requestKey: orphan.key), repository: repository),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(tester.takeException(), isNull);
      expect(find.text(l10n.deletedApp), findsOneWidget);
      expect(find.byTooltip(l10n.delete), findsOneWidget);
      expect(find.text(l10n.allow), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
      await tester.tap(find.text(l10n.deletedApp));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a sign_event request shows each part of its event', (
      tester,
    ) async {
      await pumpRequestPage(tester, request: signEventRequest());

      expect(find.text(l10n.permission_sign_event), findsOneWidget);
      expect(
        find.text(l10n.kindWithNumber(l10n.applicationSpecificData, 30078)),
        findsOneWidget,
      );
      expect(find.text('Records read time'), findsOneWidget);
      expect(find.text('d'), findsOneWidget);
      expect(find.text('seen_notifications_at'), findsOneWidget);
      expect(
        find.text(
          DateFormat.yMMMMd('en')
              .add_Hms()
              .format(DateTime.fromMillisecondsSinceEpoch(1796475746000)),
        ),
        findsOneWidget,
      );
      final id = eventToSign(signEventJson(), pubkey: firstUser).id;
      expect(find.byTooltip(id), findsOneWidget);
      expect(find.textContaining('Proof of work'), findsNothing);
      await drainMetadataRequests(tester);
    });

    for (final (nonce, isBelowTarget) in [
      (['nonce', '7'], false),
      (['nonce', '7', '0'], false),
      (['nonce', '7', '256'], true),
    ]) {
      testWidgets('the nonce tag $nonce shows the proof of work', (
        tester,
      ) async {
        final json = signEventJson(tags: [nonce]);
        await pumpRequestPage(tester, request: signEventRequest(json: json));

        final bits = leadingZeroBits(eventToSign(json, pubkey: firstUser).id);
        final text = nonce.length > 2
            ? l10n.proofOfWorkTarget(bits, int.parse(nonce[2]))
            : l10n.proofOfWork(bits);
        final colorScheme = Theme.of(tester.element(find.text(text)))
            .colorScheme;
        expect(
          tester.widget<Text>(find.text(text)).style?.color,
          isBelowTarget ? colorScheme.error : colorScheme.onSurfaceVariant,
        );
        await drainMetadataRequests(tester);
      });
    }

    testWidgets('a JSON content is shown field by field', (tester) async {
      await pumpRequestPage(
        tester,
        request: signEventRequest(
          json: signEventJson(
            kind: 40,
            content: jsonEncode({'name': 'Alice', 'about': 'Hello'}),
            tags: [],
          ),
        ),
      );

      expect(find.text('name'), findsOneWidget);
      expect(find.text('Alice'), findsOneWidget);
      expect(find.text('about'), findsOneWidget);
      expect(find.text('Hello'), findsOneWidget);
      expect(find.text(l10n.tags), findsNothing);
      await drainMetadataRequests(tester);
    });

    testWidgets('an encryption for the account itself says so', (tester) async {
      await pumpRequestPage(
        tester,
        request: bunkerRequest(
          id: 'req1',
          appPubkey: 'app1',
          command: Nip46Commands.nip44Encrypt,
          params: [firstUser, '[]'],
        ),
      );

      expect(
        find.text(l10n.requestEncryptForYourself('Alpha')),
        findsOneWidget,
      );
      expect(find.text(l10n.account), findsOneWidget);
      expect(find.text(l10n.recipient), findsNothing);
      expect(find.text(l10n.yourself), findsNothing);
      expect(find.text(l10n.textToEncrypt), findsOneWidget);
      expect(find.text('[]'), findsOneWidget);
      expect(find.text(firstUser), findsNothing);
      expect(find.text(l10n.params), findsNothing);
      await drainMetadataRequests(tester);
    });

    BunkerRequest encryptRequest(String text) => bunkerRequest(
      id: 'req1',
      appPubkey: 'app1',
      command: Nip46Commands.nip44Encrypt,
      params: [firstUser, text],
    );

    testWidgets('a JSON text to encrypt shows its tags and stays raw', (
      tester,
    ) async {
      final text = jsonEncode([
        ['relay', 'wss://one.example.com'],
        ['relay', 'wss://two.example.com'],
      ]);
      await pumpRequestPage(tester, request: encryptRequest(text));

      expect(find.text('JSON'), findsOneWidget);
      expect(find.text('relay'), findsNWidgets(2));
      expect(find.text('wss://one.example.com'), findsOneWidget);
      expect(find.text('wss://two.example.com'), findsOneWidget);
      expect(find.text(text), findsOneWidget);
      await drainMetadataRequests(tester);
    });

    testWidgets('a plain text to encrypt is not marked as JSON', (
      tester,
    ) async {
      await pumpRequestPage(tester, request: encryptRequest('Hello [world]'));

      expect(find.text('Hello [world]'), findsOneWidget);
      expect(find.text('JSON'), findsNothing);
      await drainMetadataRequests(tester);
    });

    testWidgets('a decryption names the other party', (tester) async {
      await pumpRequestPage(
        tester,
        request: bunkerRequest(
          id: 'req1',
          appPubkey: 'app1',
          command: Nip46Commands.nip04Decrypt,
          params: [secondUser, 'c2VjcmV0?iv=aXY='],
        ),
      );

      expect(
        find.text(l10n.requestDecryptWith('Alpha', shortNpub(secondUser))),
        findsOneWidget,
      );
      expect(find.text(l10n.otherParty), findsOneWidget);
      expect(find.text(shortNpub(secondUser)), findsOneWidget);
      expect(find.text(l10n.encryptedText), findsOneWidget);
      expect(find.text('c2VjcmV0?iv=aXY='), findsOneWidget);
      await drainMetadataRequests(tester);
    });

    Future<String> withAccountKey(
      WidgetTester tester, {
      required String plaintext,
    }) async {
      final keyPair = Bip340.generateKeyPair();
      repository.bunker.addPrivateKey(keyPair.privateKey);
      setBunkerApps(repository, [
        app(
          appPubkey: 'app1',
          bunkerPubkey: 'bunker',
          userPubkey: keyPair.publicKey,
          name: 'Alpha',
        ),
      ]);
      final account = const Bip340SignerFactory().create(keyPair.privateKey);
      addTearDown(account.dispose);
      return (await tester.runAsync(
        () => account.encryptNip44(
          plaintext: plaintext,
          recipientPubkey: keyPair.publicKey,
        ),
      ))!;
    }

    testWidgets('a decryption shows the text it gives the app', (tester) async {
      final plaintext = jsonEncode([
        ['relay', 'wss://relay.example.com'],
      ]);
      final ciphertext = await withAccountKey(tester, plaintext: plaintext);
      final account = repository.bunker.apps.single.userPubkey;
      await pumpRequestPage(
        tester,
        request: bunkerRequest(
          id: 'req1',
          appPubkey: 'app1',
          command: Nip46Commands.nip44Decrypt,
          params: [account, ciphertext],
        ),
      );

      expect(
        find.text(l10n.requestDecryptForYourself('Alpha')),
        findsOneWidget,
      );
      expect(find.text(l10n.otherParty), findsNothing);
      expect(find.text(l10n.decryptedText), findsOneWidget);
      expect(find.text(plaintext), findsOneWidget);
      expect(find.text(l10n.encryptedText), findsNothing);
      await drainMetadataRequests(tester);
    });

    testWidgets('a text the account cannot decrypt says so', (tester) async {
      await withAccountKey(tester, plaintext: 'unused');
      final account = repository.bunker.apps.single.userPubkey;
      await pumpRequestPage(
        tester,
        request: bunkerRequest(
          id: 'req1',
          appPubkey: 'app1',
          command: Nip46Commands.nip44Decrypt,
          params: [account, 'not a ciphertext'],
        ),
      );

      expect(find.text(l10n.cannotDecryptText), findsOneWidget);
      expect(find.text('not a ciphertext'), findsNothing);
      await drainMetadataRequests(tester);
    });

    Finder inDialog(Finder finder) =>
        find.descendant(of: find.byType(RuleDialog), matching: finder);

    testWidgets('a rule for an encryption to the account says yourself', (
      tester,
    ) async {
      await pumpRequestPage(
        tester,
        request: bunkerRequest(
          id: 'req1',
          appPubkey: 'app1',
          command: Nip46Commands.nip44Encrypt,
          params: [firstUser, '[]'],
        ),
      );
      await tester.tap(find.text(l10n.createRule));
      await tester.pumpAndSettle();

      expect(inDialog(find.text(l10n.recipient)), findsOneWidget);
      expect(inDialog(find.text(l10n.yourself)), findsOneWidget);
      expect(
        inDialog(
          find.text(l10n.ruleSummaryAllow(l10n.ruleYourselfAsRecipient)),
        ),
        findsOneWidget,
      );

      await tester.tap(inDialog(find.text(l10n.recipient)));
      await tester.pump();
      expect(
        inDialog(find.text(l10n.ruleSummaryAllow(l10n.ruleAnyRecipient))),
        findsOneWidget,
      );
      await drainMetadataRequests(tester);
    });

    testWidgets('a rule for a decryption names the other party', (
      tester,
    ) async {
      await pumpRequestPage(
        tester,
        request: bunkerRequest(
          id: 'req1',
          appPubkey: 'app1',
          command: Nip46Commands.nip04Decrypt,
          params: [secondUser, 'c2VjcmV0?iv=aXY='],
        ),
      );
      await tester.tap(find.text(l10n.createRule));
      await tester.pumpAndSettle();

      expect(inDialog(find.text(l10n.otherParty)), findsOneWidget);
      expect(inDialog(find.text(shortNpub(secondUser))), findsOneWidget);
      expect(
        inDialog(
          find.text(
            l10n.ruleSummaryAllow(l10n.ruleOnePubkey(shortNpub(secondUser))),
          ),
        ),
        findsOneWidget,
      );
      await drainMetadataRequests(tester);
    });

    testWidgets('an answer from a rule for the account says yourself', (
      tester,
    ) async {
      final request =
          bunkerRequest(
              id: 'req1',
              appPubkey: 'app1',
              status: BunkerRequestStatus.processed,
              command: Nip46Commands.nip44Encrypt,
              params: [firstUser, '[]'],
            )
            ..decision = RequestDecision.rule(
              Rule(method: 'nip44_encrypt', pubkey: firstUser),
            );
      request.answeredAt = request.date;
      await pumpRequestPage(tester, request: request);

      // In the conditions of the rule, the summary leaving it to the description.
      expect(find.text(l10n.recipient), findsOneWidget);
      expect(find.text(l10n.yourself), findsOneWidget);
      await drainMetadataRequests(tester);
    });

    for (final (age, text) in [
      (Duration.zero, l10n.receivedJustNow),
      (const Duration(minutes: 5), l10n.receivedMinutesAgo(5)),
      (const Duration(hours: 3), l10n.receivedHoursAgo(3)),
    ]) {
      testWidgets('a recent request says "$text", its date in a tooltip', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final date = DateTime.now().subtract(age);
        await pumpRequestPage(
          tester,
          request: bunkerRequest(id: 'req1', appPubkey: 'app1', date: date),
        );

        expect(find.text(text), findsOneWidget);
        expect(
          tester.getSemantics(find.text(text)),
          isSemantics(tooltip: DateFormat.yMMMMd('en').add_Hms().format(date)),
        );
        // Nothing else to detail about a pending ping.
        expect(find.byType(DetailsTable), findsNothing);
        handle.dispose();
        await drainMetadataRequests(tester);
      });
    }

    testWidgets('a request received days ago gives its date', (tester) async {
      final date = DateTime.now().subtract(const Duration(days: 2));
      await pumpRequestPage(
        tester,
        request: bunkerRequest(id: 'req1', appPubkey: 'app1', date: date),
      );

      expect(
        find.text(
          l10n.receivedOn(DateFormat.yMMMMd('en').add_Hms().format(date)),
        ),
        findsOneWidget,
      );
      await drainMetadataRequests(tester);
    });

    testWidgets('a pending request is only allowed or rejected once', (
      tester,
    ) async {
      await pumpRequestPage(tester, request: signEventRequest());

      expect(find.text(l10n.pending), findsNothing);
      expect(find.byTooltip(l10n.delete), findsNothing);
      expect(find.text(l10n.allow), findsOneWidget);
      expect(find.text(l10n.reject), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      await drainMetadataRequests(tester);
    });

    BunkerRequest vanishRequest({String relay = 'ALL_RELAYS'}) =>
        signEventRequest(
          json: signEventJson(
            kind: 62,
            content: '',
            tags: [
              ['relay', relay],
            ],
          ),
        );

    Color? allowColor(WidgetTester tester) => tester
        .widget<FilledButton>(
          find.ancestor(
            of: find.text(l10n.allow),
            matching: find.byType(FilledButton),
          ),
        )
        .style
        ?.backgroundColor
        ?.resolve({});

    testWidgets('a request to vanish warns that it erases the account', (
      tester,
    ) async {
      await pumpRequestPage(tester, request: vanishRequest());

      expect(find.text(l10n.vanishWarning), findsOneWidget);
      expect(find.text(l10n.vanishWarningMessage), findsOneWidget);
      expect(find.text(l10n.relays), findsOneWidget);
      expect(find.text(l10n.allRelays), findsOneWidget);
      expect(find.text('ALL_RELAYS'), findsNothing);
      expect(find.text(l10n.tags), findsNothing);
      expect(
        allowColor(tester),
        Theme.of(tester.element(find.text(l10n.allow))).colorScheme.error,
      );
      await drainMetadataRequests(tester);
    });

    testWidgets('a request to vanish from one relay names it', (tester) async {
      await pumpRequestPage(
        tester,
        request: vanishRequest(relay: 'wss://relay.example.com'),
      );

      expect(find.text('wss://relay.example.com'), findsOneWidget);
      expect(find.text(l10n.allRelays), findsNothing);
      await drainMetadataRequests(tester);
    });

    testWidgets('a deletion warns that relays delete its events', (
      tester,
    ) async {
      final deletion = signEventJson(
        kind: 5,
        content: '',
        tags: [
          ['e', 'a' * 64],
        ],
      );
      await pumpRequestPage(tester, request: signEventRequest(json: deletion));

      expect(find.text(l10n.deletionWarning), findsOneWidget);
      expect(find.text(l10n.vanishWarning), findsNothing);
      expect(
        allowColor(tester),
        Theme.of(tester.element(find.text(l10n.allow))).colorScheme.error,
      );
      await drainMetadataRequests(tester);
    });

    testWidgets('a request to leave a relay says so, and explains its tag', (
      tester,
    ) async {
      final leave = signEventJson(
        kind: 28936,
        content: '',
        tags: [
          ['-'],
        ],
      );
      await pumpRequestPage(tester, request: signEventRequest(json: leave));

      expect(
        find.text(l10n.kindWithNumber(l10n.requestToLeaveRelay, 28936)),
        findsOneWidget,
      );
      expect(find.text(l10n.leaveRelayWarning), findsOneWidget);
      expect(find.text(l10n.leaveRelayWarningMessage), findsOneWidget);
      expect(find.text('-'), findsOneWidget);
      expect(find.text(l10n.protectedTagNote), findsOneWidget);
      expect(allowColor(tester), isNull);
      await drainMetadataRequests(tester);
    });

    testWidgets('an ordinary request neither warns nor colors Allow', (
      tester,
    ) async {
      await pumpRequestPage(tester, request: signEventRequest());

      expect(find.text(l10n.deletionWarning), findsNothing);
      expect(find.text(l10n.vanishWarning), findsNothing);
      expect(allowColor(tester), isNull);
      await drainMetadataRequests(tester);
    });

    testWidgets('a request to vanish is allowed only once confirmed', (
      tester,
    ) async {
      await pumpRequestPage(tester, request: vanishRequest());

      await tester.tap(find.text(l10n.allow));
      await tester.pumpAndSettle();
      expect(find.text(l10n.vanishConfirmTitle), findsOneWidget);
      expect(find.text(l10n.erase), findsOneWidget);

      await tester.tap(find.text(l10n.cancel));
      await tester.pumpAndSettle();
      expect(find.text(l10n.vanishConfirmTitle), findsNothing);
      expect(find.text(l10n.allow), findsOneWidget);
      final saved = await tester.runAsync(
        () => repository.requestLog.get(vanishRequest().key),
      );
      expect(saved!.status, BunkerRequestStatus.pending);
      await drainMetadataRequests(tester);
    });

    testWidgets('a new rule for a request to vanish starts on ask', (
      tester,
    ) async {
      await pumpRequestPage(tester, request: vanishRequest());
      await tester.tap(find.text(l10n.createRule));
      await tester.pumpAndSettle();

      expect(
        find.text(
          l10n.ruleSummaryAsk(
            '${l10n.kindWithNumber(l10n.requestToVanish, 62)}, '
            '${l10n.ruleAnyTags}, ${l10n.ruleAnyContent}',
          ),
        ),
        findsOneWidget,
      );
      await drainMetadataRequests(tester);
    });

    String? Function() captureClipboard(WidgetTester tester) {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      return () => copied;
    }

    testWidgets('the raw data is folded, indented, and copied as sent', (
      tester,
    ) async {
      final copied = captureClipboard(tester);
      await pumpRequestPage(tester, request: signEventRequest());

      expect(find.text('"sign_event",'), findsNothing);

      await tester.tap(find.text(l10n.rawData));
      await tester.pumpAndSettle();
      expect(find.text('  "method": '), findsOneWidget);
      expect(find.text('"sign_event",'), findsOneWidget);
      // The event, sent as a string, is unfolded.
      expect(find.text('["d", "seen_notifications_at"]'), findsOneWidget);

      await tester.ensureVisible(find.byTooltip(l10n.copyJson));
      await tester.tap(find.byTooltip(l10n.copyJson));
      await tester.pump();
      expect(copied(), rawRequest(signEventJson()));
      await tester.pump(const Duration(seconds: 2));
      await drainMetadataRequests(tester);
    });

    testWidgets('a selection across the raw lines copies their breaks', (
      tester,
    ) async {
      final copied = captureClipboard(tester);
      await pumpRequestPage(tester, request: signEventRequest());
      await tester.tap(find.text(l10n.rawData));
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(
        tester.getTopLeft(find.text('  "id": ')) + const Offset(1, 4),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveTo(
        tester.getTopRight(find.text('"sign_event",')) + const Offset(-1, 4),
      );
      await gesture.up();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pump();

      expect(copied(), '  "id": "req1",\n  "method": "sign_event",');
      await drainMetadataRequests(tester);
    });

    testWidgets('a request saved without its raw message hides raw data', (
      tester,
    ) async {
      await pumpRequestPage(tester, request: signEventRequest(keepsRaw: false));

      expect(find.text(l10n.rawData), findsNothing);
      await drainMetadataRequests(tester);
    });

    testWidgets('a processed request can only be deleted or made a rule', (
      tester,
    ) async {
      await pumpRequestPage(
        tester,
        request: signEventRequest(status: BunkerRequestStatus.processed),
      );

      expect(find.text(l10n.allowed), findsOneWidget);
      expect(find.byTooltip(l10n.delete), findsOneWidget);
      expect(find.text(l10n.createRule), findsOneWidget);
      expect(find.text(l10n.allow), findsNothing);
      expect(find.text(l10n.reject), findsNothing);
      await drainMetadataRequests(tester);
    });

    testWidgets('a new rule keeps the d tag of an addressable event', (
      tester,
    ) async {
      await pumpRequestPage(tester, request: signEventRequest());
      await tester.tap(find.text(l10n.createRule));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.create));
      await tester.pumpAndSettle();

      expect(
        repository.bunker.apps.first.rules,
        contains(
          Rule(
            method: 'sign_event',
            kind: 30078,
            tags: [
              ['d', 'seen_notifications_at'],
            ],
          ),
        ),
      );
      await drainMetadataRequests(tester);
    });

    testWidgets('a new rule leaves out what only this request has', (
      tester,
    ) async {
      final reaction = signEventJson(
        kind: 7,
        content: '+',
        tags: [
          ['e', 'a' * 64, 'wss://relay.example.com'],
          ['p', 'b' * 64],
        ],
      );
      await pumpRequestPage(tester, request: signEventRequest(json: reaction));

      await tester.tap(find.text(l10n.createRule));
      await tester.pumpAndSettle();
      expect(
        find.text(l10n.ruleSubject(l10n.permission_sign_event, 'Alpha')),
        findsOneWidget,
      );
      expect(
        find.text(
          'aaaaaaaa...aaaa  wss://relay.example.com',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(
        find.text(shortNpub('b' * 64), findRichText: true),
        findsOneWidget,
      );
      expect(
        find.text(
          l10n.ruleSummaryAllow(
            '${l10n.kindWithNumber(l10n.reaction, 7)}, '
            '${l10n.ruleAnyTags}, ${l10n.ruleAnyContent}',
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text(l10n.create));
      await tester.pumpAndSettle();

      expect(
        repository.bunker.apps.first.rules,
        contains(Rule(method: 'sign_event', kind: 7)),
      );
      await drainMetadataRequests(tester);
    });

    testWidgets('a rule that allows signing any event warns about it', (
      tester,
    ) async {
      await pumpRequestPage(tester, request: signEventRequest());
      await tester.tap(find.text(l10n.createRule));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.ruleKind));
      await tester.tap(find.text(l10n.ruleTag('d')));
      await tester.pump();
      expect(find.text(l10n.ruleAllowsAnyEvent), findsOneWidget);
      expect(
        find.text(
          l10n.ruleSummaryAllow(
            '${l10n.ruleAnyKind}, ${l10n.ruleAnyTags}, ${l10n.ruleAnyContent}',
          ),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text(l10n.reject).last);
      await tester.pump();
      expect(find.text(l10n.ruleAllowsAnyEvent), findsNothing);
      await drainMetadataRequests(tester);
    });

    testWidgets('an ask rule leaves the pending requests to the user', (
      tester,
    ) async {
      await pumpRequestPage(tester, request: signEventRequest());
      await tester.tap(find.text(l10n.createRule));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.ruleAsk));
      await tester.pump();

      expect(find.textContaining('pending request'), findsNothing);
      expect(
        find.text(
          l10n.ruleSummaryAsk(
            '${l10n.kindWithNumber(l10n.applicationSpecificData, 30078)}, '
            '${l10n.ruleSomeTags(1)}, ${l10n.ruleAnyContent}',
          ),
        ),
        findsOneWidget,
      );
      await drainMetadataRequests(tester);
    });

    testWidgets('a new rule fills the screen of a phone', (tester) async {
      final rule = Rule(
        method: 'sign_event',
        kind: 30078,
        tags: [
          ['d', 'seen_notifications_at'],
        ],
      );
      await pumpRequestPage(
        tester,
        size: const Size(412, 915),
        request: signEventRequest(),
      );
      await tester.tap(find.text(l10n.createRule));
      await tester.pumpAndSettle();

      expect(find.text(l10n.cancel), findsNothing);
      expect(
        tester.getSize(find.byType(SegmentedButton<RuleAction>)).width,
        412 - 2 * 16,
      );

      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(repository.bunker.apps.first.rules, isNot(contains(rule)));

      await tester.tap(find.text(l10n.createRule));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.create));
      await tester.pumpAndSettle();
      expect(repository.bunker.apps.first.rules, contains(rule));
      await drainMetadataRequests(tester);
    });

    testWidgets('a request the user answered later says when and by whom', (
      tester,
    ) async {
      final request = signEventRequest(status: BunkerRequestStatus.blocked)
        ..decision = RequestDecision.user;
      request.answeredAt = request.date.add(const Duration(minutes: 2));
      await pumpRequestPage(tester, request: request);

      expect(find.text(l10n.answeredAt), findsOneWidget);
      expect(find.text(l10n.answeredBy), findsOneWidget);
      expect(find.text(l10n.answeredByYou), findsOneWidget);
      await drainMetadataRequests(tester);
    });

    testWidgets('an automatic answer names the setting that gave it', (
      tester,
    ) async {
      final request = signEventRequest(status: BunkerRequestStatus.processed)
        ..decision = const RequestDecision.permission('sign_event');
      request.answeredAt = request.date;
      await pumpRequestPage(tester, request: request);

      expect(find.text(l10n.answeredAt), findsNothing);
      expect(find.text(l10n.appBrandName), findsOneWidget);
      expect(
        find.text(l10n.decisionPermission(l10n.permission_sign_event)),
        findsOneWidget,
      );
      await drainMetadataRequests(tester);
    });

    testWidgets('an answer from a rule names the rule and its conditions', (
      tester,
    ) async {
      final request = signEventRequest(status: BunkerRequestStatus.processed)
        ..decision = RequestDecision.rule(
          Rule(
            method: 'sign_event',
            kind: 30078,
            tags: [
              ['d', 'seen_notifications_at'],
            ],
          ),
        );
      request.answeredAt = request.date;
      await pumpRequestPage(tester, request: request);

      expect(
        find.text(
          l10n.decisionRule(
            '${l10n.permission_sign_event}: ${l10n.applicationSpecificData}',
          ),
        ),
        findsOneWidget,
      );
      expect(find.text(l10n.ruleTag('d')), findsOneWidget);
      await drainMetadataRequests(tester);
    });

    testWidgets('a request answered before the decision was kept', (
      tester,
    ) async {
      await pumpRequestPage(
        tester,
        request: signEventRequest(status: BunkerRequestStatus.processed),
      );

      expect(find.text(l10n.answeredBy), findsNothing);
      expect(find.text(l10n.answeredAt), findsNothing);
      await drainMetadataRequests(tester);
    });

    testWidgets('a processed request leaves room for the app name on a phone', (
      tester,
    ) async {
      await pumpRequestPage(
        tester,
        size: const Size(375, 1400),
        request: signEventRequest(status: BunkerRequestStatus.processed),
      );

      final name = tester.renderObject<RenderParagraph>(find.text('Alpha'));
      expect(
        name.size.width,
        greaterThanOrEqualTo(name.getMaxIntrinsicWidth(double.infinity)),
      );
      await drainMetadataRequests(tester);
    });

    testWidgets('a selection across the tags copies their line breaks', (
      tester,
    ) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pumpRequestPage(tester, request: signEventRequest());

      final gesture = await tester.startGesture(
        tester.getTopLeft(find.text('d')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveTo(
        tester.getTopRight(find.text('seen_notifications_at')) +
            const Offset(-1, 4),
      );
      await gesture.up();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pump();

      expect(copied, 'd\nseen_notifications_at');
      await drainMetadataRequests(tester);
    });

    for (final brightness in Brightness.values) {
      testWidgets('is readable in the ${brightness.name} theme', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await pumpRequestPage(
          tester,
          theme: appTheme(brightness),
          request: signEventRequest(),
        );
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
        await drainMetadataRequests(tester);
        await drainMetadataRequests(tester);
      });

      testWidgets('a request to vanish is readable in the ${brightness.name} '
          'theme', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpRequestPage(
          tester,
          theme: appTheme(brightness),
          request: vanishRequest(),
        );
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
        await drainMetadataRequests(tester);
      });

      testWidgets('a JSON text to encrypt is readable in the '
          '${brightness.name} theme', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpRequestPage(
          tester,
          theme: appTheme(brightness),
          request: encryptRequest(
            jsonEncode([
              ['relay', 'wss://relay.example.com'],
            ]),
          ),
        );
        expect(find.text('JSON'), findsOneWidget);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
        await drainMetadataRequests(tester);
      });
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('the banner of the requests that wait is readable in the '
        '${brightness.name} theme', (tester) async {
      final handle = tester.ensureSemantics();
      final requests = [
        signEventRequest(),
        bunkerRequest(id: 'req2', appPubkey: 'app2'),
      ];
      for (final shown in [requests.take(1).toList(), requests]) {
        await tester.pumpWidget(
          testApp(
            Scaffold(
              bottomNavigationBar: WaitingRequestsBanner(requests: shown),
            ),
            theme: appTheme(brightness),
            repository: repository,
          ),
        );
        await tester.pump();
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      }
      handle.dispose();
      await drainMetadataRequests(tester);
    });

    testWidgets('follow changes are readable in the ${brightness.name} theme', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        testApp(
          Scaffold(
            body: PeopleChangesView(
              added: [firstUser],
              removed: [secondUser],
              isFollowList: true,
            ),
          ),
          theme: appTheme(brightness),
          repository: repository,
        ),
      );

      expect(find.text(l10n.addingFollowsCount(1)), findsOneWidget);
      expect(find.text(l10n.removingFollowsCount(1)), findsOneWidget);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
      await drainMetadataRequests(tester);
    });
  }

  group('switch account dialog', () {
    testWidgets('exposes which account is selected', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        testApp(const SizedBox(), repository: repository),
      );
      final controller = ManageAppController(
        repository,
        Nip46Connection.idOf('app1', 'bunker'),
      );
      await tester.pumpWidget(
        testApp(
          Scaffold(body: SwitchAccountDialog(controller: controller)),
          repository: repository,
        ),
      );

      List<SemanticsNode> accounts() => [
        for (final element in find.byType(ListTile).evaluate())
          tester.getSemantics(find.byWidget(element.widget)),
      ];

      expect(accounts(), [
        isSemantics(
          isSelected: true,
          isInMutuallyExclusiveGroup: true,
          hasTapAction: true,
        ),
        isSemantics(
          isSelected: false,
          isInMutuallyExclusiveGroup: true,
          hasTapAction: true,
        ),
      ]);

      await tester.tap(find.byType(ListTile).last);
      await tester.pump();

      expect(accounts(), [
        isSemantics(isSelected: false),
        isSemantics(isSelected: true),
      ]);
      controller.dispose();
      handle.dispose();
      await drainMetadataRequests(tester);
    });
  });

  group('not found page', () {
    testWidgets('an unknown app says it was not found', (tester) async {
      await tester.pumpWidget(
        testApp(const ManageAppPage(appId: 'missing'), repository: repository),
      );

      expect(tester.takeException(), isNull);
      expect(find.text(l10n.appNotFound), findsOneWidget);
      expect(find.text(l10n.appNotFoundMessage), findsOneWidget);
    });

    for (final brightness in Brightness.values) {
      testWidgets('is readable in the ${brightness.name} theme', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(
          testApp(
            NotFoundPage(
              title: l10n.requestNotFound,
              message: l10n.requestNotFoundMessage,
            ),
            theme: appTheme(brightness),
            repository: repository,
          ),
        );
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }
  });
}
