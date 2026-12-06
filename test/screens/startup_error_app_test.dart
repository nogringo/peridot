import 'package:flutter_test/flutter_test.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/screens/startup_error_app.dart';

void main() {
  testWidgets('says the keys are still there, and shows the error', (
    tester,
  ) async {
    await tester.pumpWidget(StartupErrorApp(error: StateError('no keystore')));
    await tester.pumpAndSettle();

    expect(find.text(AppLocalizationsEn().startupErrorMessage), findsOneWidget);
    expect(find.textContaining('no keystore'), findsOneWidget);
  });
}
