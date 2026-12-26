import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/screens/request/widgets/values_table.dart';

import '../helpers/localized_context.dart';

void main() {
  testWidgets('a folded value is copied whole, without its button', (
    tester,
  ) async {
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final signature = 'P72r' * 86;
    await tester.pumpWidget(
      localizedApp(
        ValuesTable(
          rows: [
            ValuesRow('signature', [signature]),
            const ValuesRow('expiry', ['1861444800']),
          ],
          valueStyle: monospace,
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getTopLeft(find.text('signature')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(
      tester.getBottomRight(find.text('1861444800')) - const Offset(1, 1),
    );
    await gesture.up();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pump();

    expect(copied, 'signature\n$signature\nexpiry\n1861444800');
  });
}
