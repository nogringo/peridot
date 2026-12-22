import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/config.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/utils/open_link.dart';

class AboutView extends StatelessWidget {
  const AboutView({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Column(
      children: [
        if (appBuildName case final version?)
          SelectableText(
            '$appTitle $version',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            TextButton(
              onPressed: () => openLink(repositoryUrl),
              child: Text(l10n.sourceCode),
            ),
            TextButton(
              onPressed: () => openLink(issuesUrl),
              child: Text(l10n.reportProblem),
            ),
          ],
        ),
      ],
    );
  }
}
