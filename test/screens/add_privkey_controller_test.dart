import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_nip49/dostr_nip49.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/models/signer_account.dart';
import 'package:peridot/screens/add_privkey/add_privkey_controller.dart';
import 'package:peridot/screens/add_privkey/add_privkey_page.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../helpers/fixtures.dart';
import '../helpers/localized_context.dart';

void main() {
  late AddPrivkeyController controller;

  late Repository repository;

  setUp(() {
    repository = testRepository();
    controller = AddPrivkeyController(
      repository,
      onAccountAdded: () {},
      onAccountCreated: (_) {},
    );
  });
  tearDown(() => controller.dispose());

  test('detects an ncryptsec regardless of case', () {
    controller.privkeyFieldController.text = ' NCRYPTSEC1abc ';
    controller.onPrivkeyFieldChanged(controller.privkeyFieldController.text);

    expect(controller.isNcryptsec, isTrue);
    expect(controller.privkey, 'ncryptsec1abc');
  });

  test('decrypts a backup whose password has uppercase letters', () async {
    final privateKey = Bip340.generateKeyPair().privateKey;
    final ncryptsec = await Ncryptsec.encrypt(
      privateKey,
      'Correct Horse',
      logN: 4,
    );

    controller.privkeyFieldController.text = ncryptsec.encode();
    controller.ncryptsecPasswordFieldController.text = ' Correct Horse ';

    expect(controller.password, 'Correct Horse');
    expect(
      await Ncryptsec.decode(controller.privkey).decrypt(controller.password),
      privateKey,
    );
  });

  test('a double tap creates a single account', () async {
    FlutterSecureStorage.setMockInitialValues({});
    await repository.open(SqliteAppStorage.inMemory());

    await Future.wait([controller.createAccount(), controller.createAccount()]);

    expect(repository.usersPubkeys, hasLength(1));
  });

  group('field errors', () {
    final l10n = AppLocalizationsEn();

    void enterKey(String key) {
      controller.privkeyFieldController.text = key;
      controller.onPrivkeyFieldChanged(key);
    }

    Future<String> newNcryptsec(WidgetTester tester) async {
      final ncryptsec = await tester.runAsync(
        () => Ncryptsec.encrypt(
          Bip340.generateKeyPair().privateKey,
          'right',
          logN: 4,
        ),
      );
      return ncryptsec!.encode();
    }

    final keyErrors = {
      '': l10n.privateKeyRequired,
      'npub1notakey': l10n.publicKeyEntered,
      'nsec1notakey': l10n.invalidNsec,
      'hello': l10n.unrecognizedKeyFormat,
      'abc123': l10n.wrongHexKeyLength(6),
      '0' * 64: l10n.invalidPrivateKey,
    };

    for (final MapEntry(key: input, value: message) in keyErrors.entries) {
      testWidgets('"$input" shows "$message" under the key field', (
        tester,
      ) async {
        final context = await pumpLocalizedContext(tester);
        enterKey(input);

        await controller.importPrivateKey(context);

        expect(controller.privkeyError, message);
        expect(controller.passwordError, isNull);
      });
    }

    testWidgets('the key of a signer account says it is already added', (
      tester,
    ) async {
      final keyPair = Bip340.generateKeyPair();
      repository.signerAccounts[keyPair.publicKey] = Nip07Account(
        keyPair.publicKey,
      );
      addTearDown(repository.signerAccounts.clear);
      final context = await pumpLocalizedContext(tester);
      enterKey(keyPair.privateKey);

      await controller.importPrivateKey(context);

      expect(controller.privkeyError, l10n.accountAlreadyAdded);
    });

    testWidgets('editing the key clears its error', (tester) async {
      final context = await pumpLocalizedContext(tester);
      await controller.importPrivateKey(context);
      expect(controller.privkeyError, isNotNull);

      controller.onPrivkeyFieldChanged('a');

      expect(controller.privkeyError, isNull);
    });

    testWidgets('a wrong password shows an error under the password field', (
      tester,
    ) async {
      final context = await pumpLocalizedContext(tester);
      enterKey(await newNcryptsec(tester));
      controller.ncryptsecPasswordFieldController.text = 'wrong';

      await tester.runAsync(() => controller.importPrivateKey(context));

      expect(controller.passwordError, l10n.decryptionFailed);
      expect(controller.privkeyError, isNull);

      controller.onPasswordFieldChanged('wrong!');
      expect(controller.passwordError, isNull);
    });

    testWidgets('an empty password asks for the password', (tester) async {
      final context = await pumpLocalizedContext(tester);
      enterKey(await newNcryptsec(tester));

      await controller.importPrivateKey(context);

      expect(controller.passwordError, l10n.pleaseEnterPassword);
      expect(controller.privkeyError, isNull);
    });

    testWidgets('a corrupted ncryptsec shows an error under the key field', (
      tester,
    ) async {
      final context = await pumpLocalizedContext(tester);
      final ncryptsec = await newNcryptsec(tester);
      enterKey(ncryptsec.substring(0, ncryptsec.length - 3));
      controller.ncryptsecPasswordFieldController.text = 'right';

      await tester.runAsync(() => controller.importPrivateKey(context));

      expect(controller.privkeyError, l10n.invalidNcryptsec);
      expect(controller.passwordError, isNull);
    });

    testWidgets('the page shows the error text', (tester) async {
      await tester.pumpWidget(
        RepositoryScope(
          repository: repository,
          child: localizedApp(const AddPrivkeyPage()),
        ),
      );
      await tester.enterText(find.byType(TextField).first, 'hello');
      await tester.tap(find.text(l10n.importKey));
      await tester.pump();

      expect(find.text(l10n.unrecognizedKeyFormat), findsOneWidget);
    });
  });
}
