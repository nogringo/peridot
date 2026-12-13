import 'dart:async';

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

/// Builds with the [requests] that expired, see [BunkerRequest.isExpiredAt],
/// and again each time another one does.
class ExpiryBuilder extends StatefulWidget {
  final List<BunkerRequest> requests;
  final Widget Function(BuildContext context, List<BunkerRequest> expired)
  builder;

  const ExpiryBuilder({
    super.key,
    required this.requests,
    required this.builder,
  });

  /// Builds with whether [request] expired.
  ExpiryBuilder.single({
    super.key,
    required BunkerRequest request,
    required Widget Function(BuildContext context, bool expired) builder,
  }) : requests = [request],
       builder = ((context, expired) => builder(context, expired.isNotEmpty));

  @override
  State<ExpiryBuilder> createState() => _ExpiryBuilderState();
}

class _ExpiryBuilderState extends State<ExpiryBuilder> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _scheduleExpiry();
  }

  @override
  void didUpdateWidget(ExpiryBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scheduleExpiry();
  }

  void _scheduleExpiry() {
    _timer?.cancel();
    _timer = null;
    final now = DateTime.now();
    DateTime? next;
    for (final request in widget.requests) {
      final expiresAt = request.expiresAt;
      if (expiresAt == null || !expiresAt.isAfter(now)) continue;
      if (next == null || expiresAt.isBefore(next)) next = expiresAt;
    }
    if (next == null) return;
    // rescheduled in case a browser fires the timer a little early
    _timer = Timer(next.difference(now), () => setState(_scheduleExpiry));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return widget.builder(context, [
      for (final request in widget.requests)
        if (request.isExpiredAt(now)) request,
    ]);
  }
}

/// When a request came, such as `Received 5 min ago` with the full date in a
/// tooltip, kept up to date while shown.
class ReceivedDate extends StatefulWidget {
  final DateTime date;
  final TextStyle? style;

  const ReceivedDate({super.key, required this.date, this.style});

  @override
  State<ReceivedDate> createState() => _ReceivedDateState();
}

class _ReceivedDateState extends State<ReceivedDate> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final fullDate = DateFormat.yMMMMd(l10n.localeName)
        .add_Hms()
        .format(widget.date);
    final ago = switch (DateTime.now().difference(widget.date)) {
      Duration(inMinutes: < 1) => l10n.receivedJustNow,
      Duration(inHours: < 1, :final inMinutes) => l10n.receivedMinutesAgo(
        inMinutes,
      ),
      Duration(inDays: < 1, :final inHours) => l10n.receivedHoursAgo(inHours),
      _ => null,
    };
    if (ago == null) {
      return Text(l10n.receivedOn(fullDate), style: widget.style);
    }
    return Tooltip(
      message: fullDate,
      child: Text(ago, style: widget.style),
    );
  }
}
