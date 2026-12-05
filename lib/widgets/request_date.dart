import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/bunker_request.dart';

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

/// The time of a request, under the header of its day.
class RequestTime extends StatelessWidget {
  final DateTime date;

  const RequestTime({super.key, required this.date});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Text(
      DateFormat.Hms(l10n.localeName).format(date),
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}
