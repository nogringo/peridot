import 'dart:async';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/controllers/signer_login.dart';
import 'package:peridot/models/signer_account.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../bunker/mocks/spy_signer.dart';
import '../helpers/fixtures.dart';

class _Login extends Controller with SignerLogin {}

void main() {
  late RelayManager relayManager;
  late _Login login;

  setUpAll(() async {
    relayManager = setUpRepositoryDependencies();
    Repository.to = Repository();
    await Repository.to.open(SqliteAppStorage.inMemory());
  });

  tearDownAll(() => relayManager.dispose());

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    login = _Login();
  });

  tearDown(() => login.dispose());

  SpySigner newSigner() => SpySigner(
    const Bip340SignerFactory().create(Bip340.generateKeyPair().privateKey),
  );

  test('an account already added closes the new signer', () async {
    final signer = newSigner();
    Repository.to.usersPubkeys.add(signer.publicKey);

    await login.loginWithSigner(
      () async => (Nip07Account(signer.publicKey), signer),
    );

    expect(login.signerError, SignerLoginError.alreadyAdded);
    expect(login.isSignerConnecting, isFalse);
    expect(signer.isDisposed, isTrue);
  });

  test('a refusal of the signer shows as such', () async {
    await login.loginWithSigner(
      () async => throw SignerRequestRejectedException(),
    );

    expect(login.signerError, SignerLoginError.rejected);
    expect(login.isSignerConnecting, isFalse);
  });

  test('a signer that does not answer shows as such', () async {
    await login.loginWithSigner(
      () async => throw SignerRequestFailedException('timeout'),
    );

    expect(login.signerError, SignerLoginError.failed);
  });

  test('a cancelled login closes the signer that comes after', () async {
    final answer = Completer<(SignerAccount, NostrSigner)>();
    final done = login.loginWithSigner(() => answer.future);
    expect(login.isSignerConnecting, isTrue);

    login.cancelSignerLogin();
    expect(login.isSignerConnecting, isFalse);

    final signer = newSigner();
    answer.complete((Nip07Account(signer.publicKey), signer));
    await done;

    expect(signer.isDisposed, isTrue);
    expect(Repository.to.usersPubkeys, isNot(contains(signer.publicKey)));
    expect(login.signerError, isNull);
  });
}
