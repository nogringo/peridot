import 'package:flutter/widgets.dart';
import 'package:peridot/l10n/app_localizations.dart';

/// The texts in the language of the system, for what has no [BuildContext].
AppLocalizations systemLocalizations() => lookupAppLocalizations(
  basicLocaleListResolution(
    WidgetsBinding.instance.platformDispatcher.locales,
    AppLocalizations.supportedLocales,
  ),
);
