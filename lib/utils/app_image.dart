import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:peridot/utils/fetch_bytes.dart';

/// The shorter side of a saved app picture, in pixels at most.
const appImageSize = 128;

const _maxDownloadBytes = 1024 * 1024;

/// The picture at [url], made small by [shrinkAppImage]. Null when it cannot
/// be fetched or decoded.
Future<Uint8List?> downloadAppImage(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
    return null;
  }

  try {
    final bytes = await fetchBytes(
      uri,
      maxBytes: _maxDownloadBytes,
    ).timeout(const Duration(seconds: 30));
    return bytes == null ? null : await shrinkAppImage(bytes);
  } catch (_) {
    return null;
  }
}

/// The first frame of [bytes], at most [appImageSize] pixels on its shorter
/// side, as a PNG. Throws when [bytes] is not an image.
Future<Uint8List> shrinkAppImage(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodecWithSize(
    await ui.ImmutableBuffer.fromUint8List(bytes),
    getTargetSize: (width, height) => width < height
        ? ui.TargetImageSize(width: min(width, appImageSize))
        : ui.TargetImageSize(height: min(height, appImageSize)),
  );
  try {
    final frame = await codec.getNextFrame();
    final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    return png!.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
  } finally {
    codec.dispose();
  }
}
