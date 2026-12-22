import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/config.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/services/update_checker.dart';
import 'package:peridot/utils/open_link.dart';
import 'package:peridot/utils/reload_page.dart';
import 'package:peridot/widgets/border_area_view.dart';

/// Takes no room while there is no newer version.
class NewVersionView extends StatelessWidget {
  final UpdateChecker checker;

  const NewVersionView({super.key, required this.checker});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return ValueListenableBuilder(
      valueListenable: checker.newVersion,
      builder: (context, version, _) {
        if (version == null) return const SizedBox.shrink();

        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: BorderAreaView(
            borderColor: theme.colorScheme.primary,
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.newVersionAvailable(version),
                  style: theme.textTheme.titleLarge,
                ),
                SizedBox(height: 16),
                if (kIsWeb)
                  FilledButton(onPressed: reloadPage, child: Text(l10n.reload))
                else
                  FilledButton(
                    onPressed: () => openLink(latestReleaseUrl),
                    child: Text(l10n.download),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
