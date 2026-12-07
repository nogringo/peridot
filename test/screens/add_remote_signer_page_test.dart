import 'dart:async';
import 'dart:ui' as ui;

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_nip46/dostr_nip46.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zxing/flutter_zxing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/screens/add_remote_signer/add_remote_signer_page.dart';
import 'package:peridot/services/remote_signers.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';
import 'package:peridot/theme.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

final l10n = AppLocalizationsEn();

class FakeRemoteSigners extends RemoteSigners {
  FakeRemoteSigners._(RelayManager relayManager)
    : super(
        relayReqs: RelayReqs(
          relayManager: relayManager,
          eventVerifier: Bip340EventVerifier(),
        ),
        relayPublishes: RelayPublishes(relayManager: relayManager),
        signerFactory: const Bip340SignerFactory(),
      );

  factory FakeRemoteSigners() => FakeRemoteSigners._(
    RelayManager(nostrTransportFactory: webSocketTransportFactory()),
  );

  final links = <String>[];
  late Completer<BunkerConnection> answer;
  late Completer<BunkerConnection> bunkerAnswer;
  late final signer = Completer<Nip46Signer>();

  @override
  Future<BunkerConnection> connectWithNostrConnect(
    NostrConnect nostrConnect, {
    Future<void>? cancel,
  }) {
    links.add(nostrConnect.nostrConnectURL);
    answer = _cancellable(cancel);
    return answer.future;
  }

  @override
  Future<BunkerConnection> connectWithBunkerUrl(
    String bunkerUrl, {
    void Function(String url)? authCallback,
    Nip46ClientMetadata? clientMetadata,
    Future<void>? cancel,
  }) {
    bunkerAnswer = _cancellable(cancel);
    return bunkerAnswer.future;
  }

  @override
  Future<Nip46Signer> createSigner(
    BunkerConnection connection, {
    void Function(String url)? authCallback,
    EventVerifier? verifier,
    Duration timeout = Nip46Signer.defaultConnectTimeout,
  }) => signer.future;

  Completer<BunkerConnection> _cancellable(Future<void>? cancel) {
    final answer = Completer<BunkerConnection>();
    cancel?.then((_) {
      if (answer.isCompleted) return;
      answer.completeError(const BunkerConnectCancelledException());
    });
    return answer;
  }
}

void main() {
  late FakeRemoteSigners remoteSigners;
  late Repository repository;

  // Started inside a testWidgets, the engine would wait on its fake clock.
  setUpAll(() => warmUpBarcodeEngine(scanner: false));

  setUp(() async {
    remoteSigners = FakeRemoteSigners();
    repository = testRepository(remoteSigners: remoteSigners);
    await repository.open(SqliteAppStorage.inMemory());
  });

  Future<void> pumpPage(
    WidgetTester tester,
    Brightness brightness, {
    Size size = const Size(800, 900),
    double pixelRatio = 1,
  }) async {
    tester.view.physicalSize = size * pixelRatio;
    tester.view.devicePixelRatio = pixelRatio;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        const RepaintBoundary(child: AddRemoteSignerPage()),
        repository: repository,
        theme: appTheme(brightness),
      ),
    );
  }

  Future<String?> readQrCode(
    WidgetTester tester, {
    double pixelRatio = 1,
  }) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find
          .ancestor(
            of: find.byType(AddRemoteSignerPage),
            matching: find.byType(RepaintBoundary),
          )
          .first,
    );
    return tester.runAsync<String?>(() async {
      final image = await boundary.toImage(pixelRatio: pixelRatio);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final barcode = await const BarcodeReader().read(
        png!.buffer.asUint8List(),
      );
      return barcode?.text;
    });
  }

  Future<void> waitForQrCode(WidgetTester tester) async {
    final painted = find.descendant(
      of: find.byType(BarcodeView),
      matching: find.byType(CustomPaint),
    );
    for (var i = 0; i < 100 && painted.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(painted, findsOneWidget);
  }

  for (final brightness in Brightness.values) {
    testWidgets('the ${brightness.name} page has a QR code of the link', (
      tester,
    ) async {
      await pumpPage(tester, brightness);
      await waitForQrCode(tester);

      expect(await readQrCode(tester), remoteSigners.links.single);
    });
  }

  testWidgets('each module of the QR code has 4 pixels', (tester) async {
    await pumpPage(tester, Brightness.light);
    final view = tester.widget<BarcodeView>(find.byType(BarcodeView));
    final symbol = await tester.runAsync(() => view.writer!.encode(view.data!));

    expect(view.width, 4 * (symbol!.width + 2 * symbol.quietZone));
  });

  testWidgets('the QR code reads on a narrow phone', (tester) async {
    await pumpPage(
      tester,
      Brightness.light,
      size: const Size(360, 800),
      pixelRatio: 3,
    );
    await waitForQrCode(tester);

    expect(await readQrCode(tester, pixelRatio: 3), remoteSigners.links.single);
  });

  Future<void> connectWithBunkerUrl(WidgetTester tester) async {
    await tester.enterText(
      find.byType(TextField),
      'bunker://${'a' * 64}?relay=wss://relay.example.com',
    );
    await tester.pump();
    await tester.ensureVisible(find.text(l10n.connect));
    await tester.tap(find.text(l10n.connect));
    await tester.pump();
    expect(find.text(l10n.waitingForSigner), findsOneWidget);
  }

  testWidgets('the link waits for a signer as long as the page is open', (
    tester,
  ) async {
    await pumpPage(tester, Brightness.light);
    await tester.pump(const Duration(days: 1));

    expect(find.byType(BarcodeView), findsOneWidget);
    expect(remoteSigners.answer.isCompleted, isFalse);
  });

  testWidgets('leaving the page stops waiting for a signer', (tester) async {
    await pumpPage(tester, Brightness.light);
    await connectWithBunkerUrl(tester);
    await tester.pumpWidget(const SizedBox());

    expect(remoteSigners.answer.isCompleted, isTrue);
    expect(remoteSigners.bunkerAnswer.isCompleted, isTrue);
  });

  testWidgets('cancelling a bunker URL keeps the link', (tester) async {
    await pumpPage(tester, Brightness.light);
    await connectWithBunkerUrl(tester);
    await tester.ensureVisible(find.text(l10n.cancel));
    await tester.tap(find.text(l10n.cancel));
    await tester.pump();

    expect(remoteSigners.bunkerAnswer.isCompleted, isTrue);
    expect(find.text(l10n.waitingForSigner), findsNothing);
    expect(find.text(l10n.signerFailed), findsNothing);
    expect(find.byType(BarcodeView), findsOneWidget);
    expect(remoteSigners.answer.isCompleted, isFalse);
  });

  Future<void> useLink(WidgetTester tester) async {
    remoteSigners.answer.complete(
      BunkerConnection(
        privateKey: 'b' * 64,
        remotePubkey: 'a' * 64,
        relays: [RelayUrl.parse('wss://relay.example.com')],
      ),
    );
    await tester.pump();
    expect(find.text(l10n.waitingForSigner), findsOneWidget);
  }

  void expectNewLink(WidgetTester tester) {
    expect(remoteSigners.links.toSet(), hasLength(2));
    expect(remoteSigners.answer.isCompleted, isFalse);
    expect(
      tester.widget<BarcodeView>(find.byType(BarcodeView)).data,
      remoteSigners.links.last,
    );
  }

  testWidgets('a login that fails leaves a new link', (tester) async {
    await pumpPage(tester, Brightness.light);
    await useLink(tester);
    remoteSigners.signer.completeError(
      SignerRequestFailedException('No answer'),
    );
    await tester.pump();

    expect(find.text(l10n.signerFailed), findsOneWidget);
    expectNewLink(tester);
  });

  testWidgets('a cancelled login leaves a new link', (tester) async {
    await pumpPage(tester, Brightness.light);
    await useLink(tester);
    await tester.ensureVisible(find.text(l10n.cancel));
    await tester.tap(find.text(l10n.cancel));
    await tester.pump();

    expect(find.text(l10n.waitingForSigner), findsNothing);
    expectNewLink(tester);
  });

  testWidgets('a link without relays has no QR code until it is renewed', (
    tester,
  ) async {
    await pumpPage(tester, Brightness.light);
    remoteSigners.answer.completeError(
      SignerRequestFailedException('The subscription closed'),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10n.relayConnectionLost), findsOneWidget);
    expect(find.byType(BarcodeView), findsNothing);

    await tester.tap(find.text(l10n.newLink));
    await tester.pump();
    await waitForQrCode(tester);

    expect(remoteSigners.links, hasLength(2));
    expect(await readQrCode(tester), remoteSigners.links.last);
  });
}
