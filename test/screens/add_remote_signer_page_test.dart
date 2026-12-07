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

  @override
  Future<BunkerConnection> connectWithNostrConnect(
    NostrConnect nostrConnect, {
    Duration timeout = Nip46Signer.defaultConnectTimeout,
  }) {
    links.add(nostrConnect.nostrConnectURL);
    answer = Completer();
    return answer.future;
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

  testWidgets('an expired link has no QR code until it is renewed', (
    tester,
  ) async {
    await pumpPage(tester, Brightness.light);
    remoteSigners.answer.completeError(
      SignerRequestFailedException('No answer'),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10n.linkExpired), findsOneWidget);
    expect(find.byType(BarcodeView), findsNothing);

    await tester.tap(find.text(l10n.newLink));
    await tester.pump();
    await waitForQrCode(tester);

    expect(remoteSigners.links, hasLength(2));
    expect(await readQrCode(tester), remoteSigners.links.last);
  });
}
