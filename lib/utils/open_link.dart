import 'package:flutter/services.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/routes/app_routes.dart';
import 'package:peridot/utils/toast_utils.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> openLink(String url) async {
  if (await _launch(url)) return;

  final context = AppRoutes.navigatorKey.currentContext;
  if (context == null || !context.mounted) return;
  showErrorToast(AppLocalizations.of(context)!.linkNotOpened(url), context);
}

Future<bool> _launch(String url) async {
  try {
    return await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
  } on PlatformException {
    return false;
  }
}
