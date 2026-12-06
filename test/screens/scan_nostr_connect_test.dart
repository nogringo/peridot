import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/screens/add_application/add_application_controller.dart';
import 'package:peridot/screens/add_application/connect_an_app_view.dart';
import 'package:peridot/screens/add_application/scan_nostr_connect_page.dart';
import 'package:peridot/storage/sqlite_app_storage.dart';

import '../helpers/fixtures.dart';
import '../helpers/test_app.dart';

final l10n = AppLocalizationsEn();
final nostrConnectUrl =
    'nostrconnect://${'a' * 64}?relay=wss://relay.example.com&secret=abc';

class FakeScannerPlatform extends MobileScannerPlatform {
  MobileScannerErrorCode? startError;

  @override
  Stream<BarcodeCapture?> get barcodesStream => const Stream.empty();

  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();

  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Widget buildCameraView() => const SizedBox();

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    if (startError case final errorCode?) {
      throw MobileScannerException(errorCode: errorCode);
    }
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      size: Size(1080, 1920),
    );
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

class FakeAddApplicationController extends AddApplicationController {
  FakeAddApplicationController(super.repository);

  final connectedUrls = <String>[];

  @override
  void connectWithNostrConnect() =>
      connectedUrls.add(nostrConnectFieldController.text);
}

void main() {
  late FakeScannerPlatform scanner;
  late Repository repository;

  setUp(() async {
    MobileScannerPlatform.instance = scanner = FakeScannerPlatform();
    repository = testRepository();
    await repository.open(SqliteAppStorage.inMemory());
  });

  void read(WidgetTester tester, String value, {BarcodeFormat? format}) =>
      tester.widget<MobileScanner>(find.byType(MobileScanner)).onDetect!(
        BarcodeCapture(
          barcodes: [
            Barcode(rawValue: value, format: format ?? BarcodeFormat.qrCode),
          ],
        ),
      );

  Future<List<String?>> openScanner(WidgetTester tester) async {
    final results = <String?>[];
    await tester.pumpWidget(
      testApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                results.add(await ScanNostrConnectPage.open(context)),
            child: const Text('open'),
          ),
        ),
        repository: repository,
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return results;
  }

  testWidgets('returns the first Nostr Connect link, once', (tester) async {
    final results = await openScanner(tester);

    read(tester, nostrConnectUrl);
    read(tester, nostrConnectUrl);
    await tester.pumpAndSettle();

    expect(results, [nostrConnectUrl]);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('keeps scanning after another QR code', (tester) async {
    final results = await openScanner(tester);

    read(tester, '3017620422003', format: BarcodeFormat.ean13);
    await tester.pump();
    expect(find.text(l10n.scanQrCodeHint), findsOneWidget);

    read(tester, 'https://example.com/%zz');
    await tester.pump();
    expect(find.text(l10n.notNostrConnectQrCode), findsOneWidget);
    expect(results, isEmpty);

    read(tester, nostrConnectUrl);
    await tester.pumpAndSettle();
    expect(results, [nostrConnectUrl]);
  });

  testWidgets('says when the camera is not allowed', (tester) async {
    scanner.startError = MobileScannerErrorCode.permissionDenied;
    await openScanner(tester);

    expect(find.text(l10n.cameraPermissionDenied), findsOneWidget);
  });

  Future<FakeAddApplicationController> pumpNostrConnectView(
    WidgetTester tester,
  ) async {
    final user = Bip340.generateKeyPair();
    repository.usersPubkeys = {user.publicKey};
    repository.bunker.addPrivateKey(user.privateKey);
    final controller = FakeAddApplicationController(repository);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      testApp(
        Scaffold(body: NostrConnectView(controller: controller)),
        repository: repository,
      ),
    );
    return controller;
  }

  testWidgets(
    'connects with the scanned link',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      final controller = await pumpNostrConnectView(tester);
      await tester.tap(find.text(l10n.scanQrCode));
      await tester.pumpAndSettle();

      read(tester, nostrConnectUrl);
      await tester.pumpAndSettle();

      expect(controller.connectedUrls, [nostrConnectUrl]);
    },
  );

  testWidgets(
    'has no scan on desktop',
    variant: TargetPlatformVariant.desktop(),
    (tester) async {
      await pumpNostrConnectView(tester);

      expect(find.text(l10n.connectWithNostrConnectUrl), findsOneWidget);
      expect(find.text(l10n.scanQrCode), findsNothing);
    },
  );
}
