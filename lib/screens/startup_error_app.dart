import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/config.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/storage/secure_storage.dart';
import 'package:peridot/theme.dart';
import 'package:peridot/widgets/empty_state_view.dart';

/// Takes the place of Peridot when it cannot read its keys or its data.
/// Running without them would save over them.
class StartupErrorApp extends StatelessWidget {
  final Object error;

  const StartupErrorApp({super.key, required this.error});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appTitle,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      home: Builder(
        builder: (context) {
          final l10n = AppLocalizations.of(context)!;
          final details = switch (error) {
            // its toString adds the whole Java stack trace
            PlatformException(:final message?) => message,
            final error => '$error',
          };
          return Scaffold(
            body: SafeArea(
              child: isKeyringMissing(error)
                  ? EmptyStateView(
                      icon: Icons.key_off_outlined,
                      title: l10n.keyringMissingTitle,
                      message: l10n.keyringMissingMessage,
                    )
                  : EmptyStateView(
                      icon: Icons.error_outline,
                      title: l10n.startupErrorTitle,
                      message: l10n.startupErrorMessage,
                      action: SelectableText(
                        details,
                        textAlign: TextAlign.center,
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }
}
