import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/screens/add_application/add_application_controller.dart';
import 'package:peridot/screens/add_application/app_configuration_view.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';
import 'package:peridot/theme.dart';
import 'package:peridot/utils/rule_risk.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

final l10n = AppLocalizationsEn();
final user = Bip340.generateKeyPair();

late Repository repository;
late AddApplicationController controller;

Rule ruleOf(String permission) => repository.bunker.apps.single.rules
    .singleWhere(Rule.fromPermission(permission).hasSameConditions);

Future<void> pumpView(
  WidgetTester tester,
  List<String> permissions, {
  ThemeData? theme,
}) async {
  setBunkerApps(repository, [
    nip46App(
      appPubkey: 'app',
      bunkerPubkey: 'bunker',
      userPubkey: user.publicKey,
      relays: const [],
      rules: [
        Rule(method: 'connect'),
        ...permissions.map(requestedRule),
        Rule(method: 'ping'),
      ],
    ),
  ]);
  controller.app = repository.bunker.apps.single;
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    testApp(
      Scaffold(
        body: SingleChildScrollView(
          child: ListenableBuilder(
            listenable: controller,
            builder: (_, _) => AppConfigurationView(controller: controller),
          ),
        ),
      ),
      theme: theme,
      repository: repository,
    ),
  );
}

void main() {
  setUp(() async {
    repository = testRepository();
    await repository.open(SqliteAppStorage.inMemory());
    repository.usersPubkeys = {user.publicKey};
    repository.bunker.addPrivateKey(user.privateKey);
    controller = AddApplicationController(repository);
  });

  tearDown(() => controller.dispose());

  test(
    'asks first for the permissions that can replace, erase or read data',
    () {
      expect(requestedRule('sign_event:1').action, RuleAction.allow);
      expect(requestedRule('nip44_encrypt').action, RuleAction.allow);
      for (final permission in [
        'sign_event',
        'sign_event:0',
        'sign_event:3',
        'sign_event:5',
        'sign_event:62',
        'sign_event:10000',
        'sign_event:10002',
        'sign_event:10019',
        'sign_event:10050',
        'sign_event:17375',
        'nip04_decrypt',
        'nip44_decrypt',
      ]) {
        expect(
          requestedRule(permission).action,
          RuleAction.ask,
          reason: permission,
        );
      }
    },
  );

  test('decrypting with a single other party is no risk', () {
    final rule = Rule(method: 'nip44_decrypt', pubkey: user.publicKey);

    expect(askIfRisky(rule).action, RuleAction.allow);
  });

  testWidgets('groups the permissions and hides connect and ping', (
    tester,
  ) async {
    await pumpView(tester, [
      'get_public_key',
      'nip04_decrypt',
      'nip44_encrypt',
      'sign_event:13',
    ]);

    expect(find.text(l10n.permissionGroupAccount), findsOneWidget);
    expect(find.text(l10n.permissionGroupEncryption), findsOneWidget);
    expect(find.text(l10n.permissionGroupSignEvents), findsOneWidget);
    expect(find.text(l10n.permission_connect), findsNothing);
    expect(find.text(l10n.permission_ping), findsNothing);
    expect(
      tester.getTopLeft(find.text(l10n.permission_nip44_encrypt)).dy,
      lessThan(tester.getTopLeft(find.text(l10n.permission_nip04_decrypt)).dy),
    );
    expect(find.text(l10n.kindWithNumber(l10n.seal, 13)), findsOneWidget);
  });

  testWidgets('puts the risky kinds first, with their warning', (tester) async {
    await pumpView(tester, [
      'sign_event:13',
      'sign_event:62',
      'sign_event:1301',
    ]);

    expect(find.text(l10n.riskVanish), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(
      tester.getTopLeft(find.text(l10n.riskVanish)).dy,
      lessThan(
        tester.getTopLeft(find.text(l10n.kindWithNumber(l10n.seal, 13))).dy,
      ),
    );
    expect(find.text(l10n.unknownEventKind(1301)), findsOneWidget);
    expect(find.text(l10n.unknownKindDescription), findsOneWidget);
  });

  testWidgets('sets the action picked for a permission', (tester) async {
    await pumpView(tester, ['get_public_key', 'sign_event:62']);

    await tester.tap(find.byTooltip(l10n.reject).last);
    await tester.pump();
    expect(ruleOf('sign_event:62').action, RuleAction.reject);

    await tester.tap(find.byTooltip(l10n.ruleAsk).first);
    await tester.pump();
    expect(ruleOf('get_public_key').action, RuleAction.ask);
  });

  for (final brightness in Brightness.values) {
    testWidgets('is readable in the ${brightness.name} theme', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpView(tester, [
        'get_public_key',
        'sign_event:62',
        'sign_event:1301',
      ], theme: appTheme(brightness));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      handle.dispose();
    });
  }
}
