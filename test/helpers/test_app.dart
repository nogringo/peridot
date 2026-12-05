import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/routes/app_routes.dart';

Widget testApp(
  Widget home, {
  required Repository repository,
  ThemeData? theme,
}) {
  return RepositoryScope(
    repository: repository,
    child: MaterialApp(
      navigatorKey: AppRoutes.navigatorKey,
      theme: theme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
}

// ProfilePicture and ProfileName start metadata lookups, which keep timers.
Future<void> drainMetadataRequests(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 6));
}
