import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/services/android_signer.dart';
import 'package:peridot/widgets/profile.dart';

/// Picks one of the signer apps of this device.
class SignerAppDialog extends StatelessWidget {
  final List<AndroidAppInfo> apps;

  const SignerAppDialog({super.key, required this.apps});

  static Future<AndroidAppInfo?> show(
    BuildContext context,
    List<AndroidAppInfo> apps,
  ) => showDialog(
    context: context,
    builder: (_) => SignerAppDialog(apps: apps),
  );

  @override
  Widget build(BuildContext context) {
    return SimpleDialog(
      title: Text(AppLocalizations.of(context)!.signerApp),
      children: [
        for (final app in apps)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            leading: CirclePicture(
              image: MemoryImage(app.icon),
              placeholder: SizedBox(),
            ),
            title: Text(app.name),
            onTap: () => Navigator.pop(context, app),
          ),
      ],
    );
  }
}
