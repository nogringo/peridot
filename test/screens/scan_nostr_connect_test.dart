import 'dart:convert';

import 'package:dostr_bip340/dostr_bip340.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zxing/flutter_zxing.dart';
import 'package:material_ui/material_ui.dart';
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

class FakeAddApplicationController extends AddApplicationController {
  FakeAddApplicationController(super.repository);

  final connectedUrls = <String>[];

  @override
  void connectWithNostrConnect() =>
      connectedUrls.add(nostrConnectFieldController.text);
}

void main() {
  late String cameraErrorCode;
  late Repository repository;

  setUp(() async {
    cameraErrorCode = 'cameraNotFound';
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/camera'),
          (_) => throw PlatformException(code: cameraErrorCode),
        );
    repository = testRepository();
    await repository.open(SqliteAppStorage.inMemory());
  });

  void read(WidgetTester tester, String value) =>
      tester.widget<BarcodeScanner>(find.byType(BarcodeScanner)).onDetect!(
        BarcodeCapture(
          barcodes: [
            Barcode(
              format: BarcodeFormat.qrCode,
              text: value,
              bytes: utf8.encode(value),
              position: const BarcodePosition(
                topLeft: Offset.zero,
                topRight: Offset(100, 0),
                bottomRight: Offset(100, 100),
                bottomLeft: Offset(0, 100),
              ),
            ),
          ],
          imageSize: const Size(720, 1280),
          time: DateTime(2026),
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
    cameraErrorCode = 'CameraAccessDenied';
    await openScanner(tester);

    expect(find.text(l10n.cameraPermissionDenied), findsOneWidget);
  });

  testWidgets('says when there is no camera', (tester) async {
    await openScanner(tester);

    expect(find.text(l10n.cameraUnavailable), findsOneWidget);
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
