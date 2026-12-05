import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/widgets/app_avatar.dart';

import '../helpers/test_app.dart';
import '../helpers/fixtures.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void main() {
  final nmail = app(
    appPubkey: 'a' * 64,
    bunkerPubkey: 'b' * 64,
    name: 'Nmail',
    image: 'https://example.com/icon.png',
  );

  late Repository repository;

  setUp(() => repository = testRepository());

  Future<void> pumpAvatar(WidgetTester tester) =>
      tester.pumpWidget(testApp(AppAvatar(app: nmail), repository: repository));

  Image? shownImage(WidgetTester tester) =>
      tester.widgetList<Image>(find.byType(Image)).firstOrNull;

  testWidgets('shows the saved picture of the app', (tester) async {
    repository.appImages[nmail.id] = _png;
    await pumpAvatar(tester);

    expect((shownImage(tester)?.image as MemoryImage).bytes, same(_png));
  });

  testWidgets('shows the initial until the picture is saved', (tester) async {
    await pumpAvatar(tester);
    expect(shownImage(tester), isNull);
    expect(find.text('N'), findsOneWidget);

    repository.appImages[nmail.id] = _png;
    repository.update();
    await tester.pump();

    expect((shownImage(tester)?.image as MemoryImage).bytes, same(_png));
  });
}
