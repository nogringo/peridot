import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/widgets/trust_level_picker.dart';

import '../helpers/localized_context.dart';

void main() {
  Future<List<AuthorisationMode>> pumpPicker(
    WidgetTester tester,
    AuthorisationMode mode,
  ) async {
    final changes = <AuthorisationMode>[];
    await tester.pumpWidget(
      localizedApp(TrustLevelPicker(mode: mode, onChanged: changes.add)),
    );
    return changes;
  }

  Future<void> tapFullyTrust(WidgetTester tester) async {
    await tester.tap(find.text('Show all levels'));
    await tester.pump();
    await tester.tap(find.text('Fully trust'));
    await tester.pumpAndSettle();
  }

  testWidgets('hides fully trust until all levels are shown', (tester) async {
    await pumpPicker(tester, AuthorisationMode.allowCommonRequests);

    expect(find.text('Fully trust'), findsNothing);

    await tester.tap(find.text('Show all levels'));
    await tester.pump();

    expect(find.text('Fully trust'), findsOneWidget);
    expect(find.text('Show all levels'), findsNothing);
  });

  testWidgets('shows fully trust when it is the current level', (
    tester,
  ) async {
    await pumpPicker(tester, AuthorisationMode.fullyTrust);

    expect(find.text('Fully trust'), findsOneWidget);
    expect(find.text('Show all levels'), findsNothing);
  });

  testWidgets('selects the other levels without confirmation', (tester) async {
    final changes = await pumpPicker(tester, AuthorisationMode.alwaysAsk);

    await tester.tap(find.text('Smart mode'));
    await tester.pump();

    expect(changes, [AuthorisationMode.allowCommonRequests]);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('keeps the level when fully trust is cancelled', (tester) async {
    final changes = await pumpPicker(tester, AuthorisationMode.alwaysAsk);

    await tapFullyTrust(tester);
    expect(find.text('Fully trust this app?'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(changes, isEmpty);
  });

  testWidgets('selects fully trust once confirmed', (tester) async {
    final changes = await pumpPicker(tester, AuthorisationMode.alwaysAsk);

    await tapFullyTrust(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Fully trust'),
      ),
    );
    await tester.pumpAndSettle();

    expect(changes, [AuthorisationMode.fullyTrust]);
  });
}
