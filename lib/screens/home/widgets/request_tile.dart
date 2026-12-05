import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/utils/translate_permission.dart';
import 'package:peridot/widgets/app_avatar.dart';
import 'package:peridot/widgets/status_chip.dart';

/// A request in a list of the home page, under the header of its day.
class RequestTile extends StatelessWidget {
  final BunkerRequest request;
  final App app;
  final bool showsStatus;
  final VoidCallback onTap;

  const RequestTile({
    super.key,
    required this.request,
    required this.app,
    this.showsStatus = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return ListTile(
      leading: AppAvatar(app: app),
      title: Row(
        spacing: 8,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Text(
              app.name ?? l10n.unnamedApp,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            DateFormat.Hms(l10n.localeName).format(request.date),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
      subtitle: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Text(
              translatePermission(
                context,
                request.originalRequest.commandString,
              ),
            ),
          ),
          if (showsStatus) StatusIcon(status: request.status),
        ],
      ),
      onTap: onTap,
    );
  }
}

/// [requests], newest first, with each day before its first request.
List<Object> withDays(List<BunkerRequest> requests) {
  final entries = <Object>[];
  DateTime? day;
  for (final request in requests) {
    final requestDay = DateUtils.dateOnly(request.date);
    if (requestDay != day) entries.add(day = requestDay);
    entries.add(request);
  }
  return entries;
}

class DayHeader extends StatelessWidget {
  final DateTime day;

  const DayHeader({super.key, required this.day});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final now = DateTime.now();
    // Built from the parts, since a day is not always 24 hours long.
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final label = DateUtils.isSameDay(day, now)
        ? l10n.today
        : DateUtils.isSameDay(day, yesterday)
        ? l10n.yesterday
        : DateFormat.yMMMMd(l10n.localeName).format(day);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Semantics(
        header: true,
        child: Text(
          label,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
