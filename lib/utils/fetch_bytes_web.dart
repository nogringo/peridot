import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// The body of [uri], null when the answer is not a 200 or is over [maxBytes].
Future<Uint8List?> fetchBytes(Uri uri, {required int maxBytes}) async {
  final response = await web.window
      .fetch(
        uri.toString().toJS,
        web.RequestInit(referrerPolicy: 'no-referrer', credentials: 'omit'),
      )
      .toDart;
  if (response.status != 200) return null;

  final length = int.tryParse(response.headers.get('content-length') ?? '');
  if (length != null && length > maxBytes) return null;

  final bytes = (await response.arrayBuffer().toDart).toDart.asUint8List();
  return bytes.length > maxBytes ? null : bytes;
}
