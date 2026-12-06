import 'package:flutter/services.dart';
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

  testWidgets('asks for a keyring when none answers', (tester) async {
    await tester.pumpWidget(
      StartupErrorApp(
        error: PlatformException(
          code: 'Libsecret error',
          message:
              'secret_service_get_sync: The name org.freedesktop.secrets was '
              'not provided by any .service files',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(AppLocalizationsEn().keyringMissingMessage),
      findsOneWidget,
    );
    expect(find.text(AppLocalizationsEn().startupErrorTitle), findsNothing);
  });

  testWidgets('does not ask for a keyring when it is locked', (tester) async {
    await tester.pumpWidget(
      StartupErrorApp(
        error: PlatformException(
          code: 'KeyringLocked',
          message: 'KeyringLocked',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(AppLocalizationsEn().startupErrorTitle), findsOneWidget);
    expect(find.text('KeyringLocked'), findsOneWidget);
  });
}
