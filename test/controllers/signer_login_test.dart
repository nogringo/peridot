import 'dart:async';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_nip46/dostr_nip46.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/controllers/signer_login.dart';
import 'package:peridot/models/signer_account.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../bunker/mocks/spy_signer.dart';
import '../helpers/fixtures.dart';

class _Login extends Controller with SignerLogin {
  @override
  final Repository repository;

  int accountsAdded = 0;

  _Login(this.repository);

  @override
  void Function() get onAccountAdded =>
      () => accountsAdded++;
}

void main() {
  late RelayManager relayManager;
  late Repository repository;
  late _Login login;

  setUpAll(
    () => relayManager = RelayManager(
      nostrTransportFactory: webSocketTransportFactory(),
    ),
  );

  tearDownAll(() => relayManager.dispose());

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    repository = testRepository(relayManager: relayManager);
    await repository.open(SqliteAppStorage.inMemory());
    login = _Login(repository);
  });

  tearDown(() => login.dispose());

  SpySigner newSigner() => SpySigner(
    const Bip340SignerFactory().create(Bip340.generateKeyPair().privateKey),
  );

  test('an account already added closes the new signer', () async {
    final signer = newSigner();
    repository.usersPubkeys.add(signer.publicKey);

    await login.loginWithSigner(
      (_) async => (Nip07Account(signer.publicKey), signer),
    );

    expect(login.signerError, SignerLoginError.alreadyAdded);
    expect(login.isSignerConnecting, isFalse);
    expect(signer.isDisposed, isTrue);
  });

  test('a refusal of the signer shows as such', () async {
    await login.loginWithSigner(
      (_) async => throw SignerRequestRejectedException(),
    );

    expect(login.signerError, SignerLoginError.rejected);
    expect(login.isSignerConnecting, isFalse);
  });

  test('a signer that does not answer shows as such', () async {
    await login.loginWithSigner(
      (_) async => throw SignerRequestFailedException('timeout'),
    );

    expect(login.signerError, SignerLoginError.failed);
  });

  test('a cancelled login closes the signer that comes after', () async {
    final answer = Completer<(SignerAccount, NostrSigner)>();
    final done = login.loginWithSigner((_) => answer.future);
    expect(login.isSignerConnecting, isTrue);

    login.cancelSignerLogin();
    expect(login.isSignerConnecting, isFalse);

    final signer = newSigner();
    answer.complete((Nip07Account(signer.publicKey), signer));
    await done;

    expect(signer.isDisposed, isTrue);
    expect(repository.usersPubkeys, isNot(contains(signer.publicKey)));
    expect(login.signerError, isNull);
  });

  test('a later login abandons the one before', () async {
    final first = login.loginWithSigner((abandoned) async {
      await abandoned;
      throw const BunkerConnectCancelledException();
    });
    final answer = Completer<(SignerAccount, NostrSigner)>();
    final second = login.loginWithSigner((_) => answer.future);
    await first;

    expect(login.isSignerConnecting, isTrue);
    expect(login.signerError, isNull);

    answer.completeError(SignerRequestRejectedException());
    await second;

    expect(login.signerError, SignerLoginError.rejected);
  });
}
