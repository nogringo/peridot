import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/l10n/app_localizations_en.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/screens/settings/about_view.dart';
import 'package:toastification/toastification.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

final l10n = AppLocalizationsEn();

class FakeUrlLauncher extends UrlLauncherPlatform {
  final opened = <String>[];
  Future<bool> Function() answer = () async => true;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) {
    expect(options.mode, PreferredLaunchMode.externalApplication);
    opened.add(url);
    return answer();
  }
}

void main() {
  late FakeUrlLauncher launcher;

  setUp(() => UrlLauncherPlatform.instance = launcher = FakeUrlLauncher());

  Future<void> show(WidgetTester tester) => tester.pumpWidget(
    ToastificationWrapper(
      child: MaterialApp(
        navigatorKey: AppRoutes.navigatorKey,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: AboutView()),
      ),
    ),
  );

  testWidgets('the links open the repository and its issues', (tester) async {
    await show(tester);
    await tester.tap(find.text(l10n.sourceCode));
    await tester.tap(find.text(l10n.reportProblem));
    await tester.pumpAndSettle();

    expect(launcher.opened, [
      'https://github.com/nogringo/peridot',
      'https://github.com/nogringo/peridot/issues',
    ]);
    expect(find.textContaining('Could not open'), findsNothing);
  });

  for (final (name, answer) in <(String, Future<bool> Function())>[
    ('refuses', () async => false),
    ('throws', () async => throw PlatformException(code: 'Launch Error')),
  ]) {
    testWidgets('a system that $name shows the link', (tester) async {
      launcher.answer = answer;
      await show(tester);
      await tester.tap(find.text(l10n.sourceCode));
      // The toast enters over several frames.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }

      expect(
        find.text(l10n.linkNotOpened('https://github.com/nogringo/peridot')),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    });
  }
}
