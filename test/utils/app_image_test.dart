@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/utils/app_image.dart';
import 'package:peridot/utils/fetch_bytes_io.dart';

Future<Uint8List> _png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF2E7D32),
  );
  final image = await recorder.endRecording().toImage(width, height);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return png!.buffer.asUint8List();
}

Future<(int, int)> _sizeOf(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  final image = (await codec.getNextFrame()).image;
  final size = (image.width, image.height);
  image.dispose();
  codec.dispose();
  return size;
}

void main() {
  group('shrinkAppImage', () {
    test('brings the shorter side down to the saved size', () async {
      expect(await _sizeOf(await shrinkAppImage(await _png(600, 300))), (
        256,
        128,
      ));
      expect(await _sizeOf(await shrinkAppImage(await _png(200, 400))), (
        128,
        256,
      ));
    });

    test('leaves a small picture at its size', () async {
      expect(await _sizeOf(await shrinkAppImage(await _png(48, 64))), (48, 64));
    });

    test('throws on what is not a picture', () {
      expect(
        shrinkAppImage(Uint8List.fromList('<svg/>'.codeUnits)),
        throwsA(anything),
      );
    });
  });

  group('downloading', () {
    late HttpServer server;
    final served = <String, (int, List<int>)>{};

    setUp(() async {
      served.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) {
        final (status, body) = served[request.uri.path] ?? (404, const <int>[]);
        request.response
          ..statusCode = status
          ..add(body)
          ..close();
      });
    });

    tearDown(() => server.close(force: true));

    Uri url(String path) => Uri.parse('http://127.0.0.1:${server.port}$path');

    test('fetchBytes returns the body of a 200', () async {
      served['/ok'] = (200, [1, 2, 3]);
      expect(await fetchBytes(url('/ok'), maxBytes: 3), [1, 2, 3]);
    });

    test('fetchBytes gives nothing over the limit or on an error', () async {
      served['/big'] = (200, List.filled(10, 0));
      served['/gone'] = (500, [1]);
      expect(await fetchBytes(url('/big'), maxBytes: 9), isNull);
      expect(await fetchBytes(url('/gone'), maxBytes: 9), isNull);
      expect(await fetchBytes(url('/missing'), maxBytes: 9), isNull);
    });

    test('downloadAppImage gives a small picture', () async {
      served['/icon.png'] = (200, await _png(512, 512));
      final image = await downloadAppImage(url('/icon.png').toString());
      expect(await _sizeOf(image!), (128, 128));
    });

    test('downloadAppImage gives nothing for what it cannot use', () async {
      served['/page'] = (200, '<html></html>'.codeUnits);
      expect(await downloadAppImage(url('/page').toString()), isNull);
      expect(await downloadAppImage(url('/missing').toString()), isNull);
      expect(await downloadAppImage('file:///etc/hosts'), isNull);
      expect(await downloadAppImage('not a url'), isNull);
    });
  });
}
