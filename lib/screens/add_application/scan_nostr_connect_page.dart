import 'package:flutter/foundation.dart';
import 'package:flutter_zxing/flutter_zxing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';

/// Pops with the first nostrconnect:// link the camera reads in a QR code.
class ScanNostrConnectPage extends StatefulWidget {
  const ScanNostrConnectPage({super.key});

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Covers the home navigation too.
  static Future<String?> open(BuildContext context) =>
      Navigator.of(context, rootNavigator: true).push<String>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => const ScanNostrConnectPage(),
        ),
      );

  @override
  State<ScanNostrConnectPage> createState() => _ScanNostrConnectPageState();
}

class _ScanNostrConnectPageState extends State<ScanNostrConnectPage> {
  final _scannerController = ScannerController(
    formats: {BarcodeFormat.qrCode},
    // Unlike ReaderOptions.camera(), reads the light on dark codes of dark themes.
    options: const ReaderOptions(),
    scanWindow: const ScanWindow.full(),
    maxBarcodes: null,
  );
  bool _isDone = false;
  bool _readAnotherCode = false;

  @override
  void dispose() {
    _scannerController.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_isDone || !mounted) return;
    final url = capture.barcodes
        .map((barcode) => barcode.text.trim())
        .where((value) => NostrConnectUrl.tryParse(value) != null)
        .firstOrNull;
    if (url == null) {
      setState(() => _readAnotherCode = true);
      return;
    }
    _isDone = true;
    Navigator.pop(context, url);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.scanQrCode)),
      body: Column(
        children: [
          Expanded(
            child: BarcodeScanner(
              controller: _scannerController,
              onDetect: _onDetect,
              overlayBuilder: (_, _) => const SizedBox.shrink(),
              placeholderBuilder: (_) => const ColoredBox(color: Colors.black),
              errorBuilder: (context, error) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    error is CameraPermissionException
                        ? l10n.cameraPermissionDenied
                        : l10n.cameraUnavailable,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _readAnotherCode
                      ? l10n.notNostrConnectQrCode
                      : l10n.scanQrCodeHint,
                  textAlign: TextAlign.center,
                  style: _readAnotherCode
                      ? TextStyle(color: Theme.of(context).colorScheme.error)
                      : null,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
