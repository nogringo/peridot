import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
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
  bool _isDone = false;
  bool _readAnotherCode = false;

  void _onDetect(BarcodeCapture capture) {
    if (_isDone || !mounted) return;
    final values = [
      for (final barcode in capture.barcodes)
        if (barcode.format == BarcodeFormat.qrCode) ?barcode.rawValue?.trim(),
    ];
    if (values.isEmpty) return;

    final url = values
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
            child: MobileScanner(
              onDetect: _onDetect,
              errorBuilder: (context, error) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    error.errorCode == MobileScannerErrorCode.permissionDenied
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
