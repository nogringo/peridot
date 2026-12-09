import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';
import 'package:peridot/utils/describe_rule.dart';
import 'package:peridot/widgets/rule_dialog.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

final l10n = AppLocalizationsEn();
final forAnHour = l10n.ruleFor(l10n.durationHours(1));

late Repository repository;

App appWith(List<Rule> rules) => nip46App(
  appPubkey: 'app',
  bunkerPubkey: 'bunker',
  userPubkey: 'user',
  relays: const [],
  rules: rules,
  isEnabled: true,
);

Future<void> openDialog(
  WidgetTester tester, {
  required App app,
  required Rule rule,
  required bool isNew,
}) async {
  await tester.pumpWidget(
    testApp(
      Builder(
        builder: (context) => TextButton(
          onPressed: () =>
              RuleDialog.show(context, rule: rule, isNew: isNew, app: app),
          child: const Text('open'),
        ),
      ),
      repository: repository,
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// Opens the dialog on [rule] of [app], and makes it last an hour.
Future<void> giveAnHour(
  WidgetTester tester, {
  required App app,
  required Rule rule,
  required bool isNew,
}) async {
  await openDialog(tester, app: app, rule: rule, isNew: isNew);
  await tester.tap(find.text(l10n.rulePermanent));
  await tester.pumpAndSettle();
  await tester.tap(find.text(l10n.durationHours(1)).last);
  await tester.pumpAndSettle();
}

String titleOf(WidgetTester tester, Rule rule) =>
    ruleTitle(tester.element(find.byType(RuleDialog)), rule);

void main() {
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    repository = testRepository();
    await repository.open(SqliteAppStorage.inMemory());
  });

  testWidgets('a rule with an end says that its requests then wait', (
    tester,
  ) async {
    final rule = Rule(method: 'sign_event', kind: 1);
    await giveAnHour(tester, app: appWith([]), rule: rule, isNew: true);

    expect(find.text(l10n.ruleEndAsks(forAnHour)), findsOneWidget);
  });

  testWidgets('a rule with an end names the broader rule that allows after '
      'it', (tester) async {
    final anyKind = Rule(method: 'sign_event');
    final kind1 = Rule(method: 'sign_event', kind: 1);
    await giveAnHour(
      tester,
      app: appWith([anyKind, kind1]),
      rule: kind1,
      isNew: false,
    );

    expect(
      find.text(l10n.ruleEndAllows(forAnHour, titleOf(tester, anyKind))),
      findsOneWidget,
    );
  });

  testWidgets('a new rule with an end names the rule it replaces until then', (
    tester,
  ) async {
    final rejected = Rule(
      method: 'sign_event',
      kind: 1,
      action: RuleAction.reject,
    );
    await giveAnHour(
      tester,
      app: appWith([Rule(method: 'sign_event'), rejected]),
      rule: Rule(method: 'sign_event', kind: 1),
      isNew: true,
    );

    expect(
      find.text(l10n.ruleEndRejects(forAnHour, titleOf(tester, rejected))),
      findsOneWidget,
    );
  });

  testWidgets('the dialog shows the whole value of a tag', (tester) async {
    const url =
        'https://github.com/nogringo/nostr-mail-client/releases/download/'
        'v1.4.0/app-arm64-v8a.apk';
    await openDialog(
      tester,
      app: appWith([]),
      rule: Rule(
        method: 'sign_event',
        kind: 3063,
        tags: const [
          ['url', url],
        ],
      ),
      isNew: true,
    );

    final value = tester.renderObject<RenderParagraph>(find.text(url));
    expect(value.didExceedMaxLines, isFalse);
  });

  testWidgets('the dialog counts the pending requests that the rule answers', (
    tester,
  ) async {
    final app = appWith([]);
    setBunkerApps(repository, [app]);
    // gift wraps, each from a key of its own
    final senders = [for (final digit in '123'.split('')) digit * 64];
    Future<void> receive(String sender) => repository.requestLog.put(
      bunkerRequest(
        id: sender,
        command: Nip46Commands.nip44Decrypt,
        params: [sender, 'text'],
      ),
    );
    await senders.map(receive).wait;
    await openDialog(
      tester,
      app: app,
      rule: Rule(
        method: 'nip44_decrypt',
        pubkey: senders.first,
        action: RuleAction.ask,
      ),
      isNew: true,
    );
    expect(find.textContaining('pending request'), findsNothing);

    await tester.tap(find.text(l10n.allow));
    await tester.pumpAndSettle();
    expect(find.text(l10n.ruleAnswersPending(1)), findsOneWidget);

    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.pumpAndSettle();
    expect(find.text(l10n.ruleAnswersPending(3)), findsOneWidget);
    expect(find.text(l10n.ruleAllowsAnyMessage), findsOneWidget);

    await receive('4' * 64);
    await tester.pumpAndSettle();
    expect(find.text(l10n.ruleAnswersPending(4)), findsOneWidget);
    await drainMetadataRequests(tester);
  });
}
