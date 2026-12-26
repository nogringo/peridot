import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zxing/flutter_zxing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/screens/add_application/add_application_controller.dart';
import 'package:peridot/screens/add_application/add_application_page.dart';
import 'package:peridot/screens/add_application/connect_an_app_view.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

final l10n = AppLocalizationsEn();

late Repository repository;

void addUser() {
  final user = Bip340.generateKeyPair();
  repository.usersPubkeys = {...repository.usersPubkeys, user.publicKey};
  repository.bunker.addPrivateKey(user.privateKey);
}

Future<AddApplicationController> pumpView(WidgetTester tester) async {
  final controller = AddApplicationController(repository);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    testApp(
      Scaffold(
        body: SingleChildScrollView(
          child: ListenableBuilder(
            listenable: controller,
            builder: (_, _) => ConnectAnAppView(controller: controller),
          ),
        ),
      ),
      repository: repository,
    ),
  );
  return controller;
}

Finder get connectButton => find.widgetWithText(FilledButton, l10n.connect);

void main() {
  setUp(() async {
    repository = testRepository();
    await repository.open(SqliteAppStorage.inMemory());
    addUser();
  });

  testWidgets('shows the bunker link and that it waits for the app', (
    tester,
  ) async {
    final controller = await pumpView(tester);

    expect(find.text(controller.bunkerUrl!), findsOneWidget);
    expect(find.text(l10n.waitingForTheApp), findsOneWidget);
  });

  testWidgets('copies the bunker link and shows it for 2 seconds', (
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
    final controller = await pumpView(tester);

    await tester.tap(find.byTooltip(l10n.copyLink));
    await tester.pump();

    expect(copied, controller.bunkerUrl);
    expect(find.byTooltip(l10n.copied), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));

    expect(find.byTooltip(l10n.copyLink), findsOneWidget);
    expect(find.byIcon(Icons.copy), findsOneWidget);
  });

  testWidgets('shows the QR code of the bunker link on demand', (tester) async {
    await pumpView(tester);
    expect(find.byType(BarcodeView), findsNothing);

    await tester.tap(find.byTooltip(l10n.showQrCode));
    await tester.pump();
    expect(find.byType(BarcodeView), findsOneWidget);

    await tester.tap(find.byTooltip(l10n.hideQrCode));
    await tester.pump();
    expect(find.byType(BarcodeView), findsNothing);
  });

  testWidgets('says when the text is not a nostrconnect:// link', (
    tester,
  ) async {
    await pumpView(tester);
    expect(tester.widget<FilledButton>(connectButton).onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'https://example.com');
    await tester.pump();
    await tester.tap(connectButton);
    await tester.pump();
    expect(find.text(l10n.invalidNostrConnectUrl), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'nostrconnect://');
    await tester.pump();
    expect(find.text(l10n.invalidNostrConnectUrl), findsNothing);
  });

  group('the account step', () {
    Future<void> pumpPage(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        testApp(const AddApplicationPage(), repository: repository),
      );
    }

    testWidgets('is hidden with a single account', (tester) async {
      await pumpPage(tester);

      expect(find.text(l10n.account), findsNothing);
      expect(find.text(l10n.connection), findsOneWidget);
      await drainMetadataRequests(tester);
    });

    testWidgets('is there with several accounts', (tester) async {
      addUser();
      await pumpPage(tester);

      expect(find.text(l10n.account), findsOneWidget);
      await drainMetadataRequests(tester);
    });

    testWidgets('exposes which account is selected', (tester) async {
      final handle = tester.ensureSemantics();
      addUser();
      await pumpPage(tester);

      List<SemanticsNode> accounts() => [
        for (final element in find.byType(ListTile).evaluate())
          tester.getSemantics(find.byWidget(element.widget)),
      ];
      expect(accounts(), [
        isSemantics(isSelected: true, isInMutuallyExclusiveGroup: true),
        isSemantics(isSelected: false, isInMutuallyExclusiveGroup: true),
      ]);

      await tester.tap(find.byType(ListTile).last);
      await tester.pump();

      expect(accounts(), [
        isSemantics(isSelected: false),
        isSemantics(isSelected: true),
      ]);
      handle.dispose();
      await drainMetadataRequests(tester);
    });

    testWidgets('can be reopened to connect the app to another account', (
      tester,
    ) async {
      addUser();
      await pumpPage(tester);
      String bunkerUrl() =>
          tester.widget<Text>(find.textContaining(RegExp('^bunker://'))).data!;

      await tester.tap(find.text(l10n.continueButton));
      await tester.pump(kThemeAnimationDuration);
      final firstUrl = bunkerUrl();
      expect(find.text(l10n.continueButton), findsNothing);
      expect(
        tester.widget<Stepper>(find.byType(Stepper)).steps.map((s) => s.state),
        [StepState.editing, StepState.disabled, StepState.disabled],
      );

      await tester.tap(find.text(l10n.account));
      await tester.pump(kThemeAnimationDuration);
      expect(find.text(l10n.chooseTheAccountToSignWith), findsOneWidget);

      await tester.tap(find.byType(ListTile).last);
      await tester.pump();
      await tester.tap(find.text(l10n.continueButton));
      await tester.pump(kThemeAnimationDuration);
      expect(bunkerUrl(), isNot(firstUrl));
      await drainMetadataRequests(tester);
    });
  });
}
