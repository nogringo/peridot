import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/models/bunker_request.dart';

(String, Color, IconData) _statusLook(
  BuildContext context,
  BunkerRequestStatus status,
) {
  final l10n = AppLocalizations.of(context)!;
  final colorScheme = Theme.of(context).colorScheme;
  return switch (status) {
    BunkerRequestStatus.pending => (
      l10n.pending,
      colorScheme.tertiary,
      Icons.access_time,
    ),
    BunkerRequestStatus.blocked => (
      l10n.blocked,
      colorScheme.error,
      Icons.block,
    ),
    BunkerRequestStatus.processed => (
      l10n.allowed,
      colorScheme.primary,
      Icons.check_circle,
    ),
    BunkerRequestStatus.failed => (
      l10n.failed,
      colorScheme.error,
      Icons.error_outline,
    ),
  };
}

class StatusChip extends StatelessWidget {
  final BunkerRequestStatus status;

  const StatusChip({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final (label, color, icon) = _statusLook(context, status);
    return Chip(
      avatar: Icon(icon, size: 16, color: color),
      label: Text(label, style: TextStyle(color: color)),
      shape: StadiumBorder(side: BorderSide(color: color)),
      backgroundColor: color.withValues(alpha: 0.1),
    );
  }
}

/// The status in a long list, where a chip on every row would be noise.
class StatusIcon extends StatelessWidget {
  final BunkerRequestStatus status;

  const StatusIcon({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final (label, color, icon) = _statusLook(context, status);
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Icon(icon, size: 18, color: color, semanticLabel: label),
    );
  }
}
