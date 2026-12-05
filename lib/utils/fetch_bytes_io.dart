import 'dart:io';
import 'dart:typed_data';

/// The body of [uri], null when the answer is not a 200 or is over [maxBytes].
Future<Uint8List?> fetchBytes(Uri uri, {required int maxBytes}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final response = await (await client.getUrl(uri)).close();
    if (response.statusCode != HttpStatus.ok ||
        response.contentLength > maxBytes) {
      return null;
    }

    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      bytes.add(chunk);
      if (bytes.length > maxBytes) return null;
    }
    return bytes.takeBytes();
  } finally {
    client.close(force: true);
  }
}
