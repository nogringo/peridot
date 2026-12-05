import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:peridot/widgets/trust_level_options_view.dart';

/// [AuthorisationMode.fullyTrust] stays hidden until asked for, and is only
/// passed to [onChanged] once the user has confirmed it.
class TrustLevelPicker extends StatefulWidget {
  final AuthorisationMode mode;
  final ValueChanged<AuthorisationMode> onChanged;

  const TrustLevelPicker({
    super.key,
    required this.mode,
    required this.onChanged,
  });

  @override
  State<TrustLevelPicker> createState() => _TrustLevelPickerState();
}

class _TrustLevelPickerState extends State<TrustLevelPicker> {
  bool _showAllLevels = false;

  Future<void> _select(AuthorisationMode mode) async {
    if (mode == AuthorisationMode.fullyTrust && !await _confirmFullyTrust()) {
      return;
    }
    widget.onChanged(mode);
  }

  Future<bool> _confirmFullyTrust() async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.fullyTrustConfirmTitle),
        content: Text(l10n.fullyTrustConfirmMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.fullyTrust),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final showFullyTrust =
        _showAllLevels || widget.mode == AuthorisationMode.fullyTrust;
    final modes = [
      AuthorisationMode.alwaysAsk,
      AuthorisationMode.allowCommonRequests,
      if (showFullyTrust) AuthorisationMode.fullyTrust,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, mode) in modes.indexed) ...[
          if (index > 0) SizedBox(height: 8),
          TrustLevelOptionsView(
            appMode: widget.mode,
            optionMode: mode,
            onSelected: () => _select(mode),
          ),
        ],
        if (!showFullyTrust) ...[
          SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => setState(() => _showAllLevels = true),
              icon: Icon(Icons.expand_more),
              label: Text(l10n.showAllTrustLevels),
            ),
          ),
        ],
      ],
    );
  }
}
