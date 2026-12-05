import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/widgets/app_avatar.dart';

import '../helpers/test_app.dart';
import '../helpers/fixtures.dart';

void main() {
  const image = 'https://example.com/icon.png';

  Future<void> pumpAvatar(WidgetTester tester, App app) => tester.pumpWidget(
    testApp(AppAvatar(app: app), repository: testRepository()),
  );

  testWidgets('shows the picture the app gave', (tester) async {
    await pumpAvatar(
      tester,
      App(
        appPubkey: 'a' * 64,
        bunkerPubkey: 'b' * 64,
        userPubkey: 'user',
        name: 'Nmail',
        image: image,
        relays: const [],
      ),
    );

    final picture = tester.widget<Image>(find.byType(Image));
    expect((picture.image as NetworkImage).url, image);
  });

  testWidgets('shows the initial of an app without picture', (tester) async {
    await pumpAvatar(
      tester,
      app(appPubkey: 'a' * 64, bunkerPubkey: 'b' * 64, name: 'Nmail'),
    );

    expect(find.byType(Image), findsNothing);
    expect(find.text('N'), findsOneWidget);
  });
}
