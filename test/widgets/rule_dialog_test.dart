import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/utils/describe_rule.dart';
import 'package:peridot/widgets/rule_dialog.dart';

import '../helpers/fixtures.dart';

final l10n = AppLocalizationsEn();
final forAnHour = l10n.ruleFor(l10n.durationHours(1));

App appWith(List<Rule> rules) => nip46App(
  appPubkey: 'app',
  bunkerPubkey: 'bunker',
  userPubkey: 'user',
  relays: const [],
  rules: rules,
);

/// Opens the dialog on [rule] of [app], and makes it last an hour.
Future<void> giveAnHour(
  WidgetTester tester, {
  required App app,
  required Rule rule,
  required bool isNew,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () =>
              RuleDialog.show(context, rule: rule, isNew: isNew, app: app),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(l10n.rulePermanent));
  await tester.pumpAndSettle();
  await tester.tap(find.text(l10n.durationHours(1)).last);
  await tester.pumpAndSettle();
}

String titleOf(WidgetTester tester, Rule rule) =>
    ruleTitle(tester.element(find.byType(RuleDialog)), rule);

void main() {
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
}
