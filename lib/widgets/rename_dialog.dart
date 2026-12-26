import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';

/// Pops with the new, trimmed name, or with null when cancelled.
class RenameDialog extends StatefulWidget {
  final String? name;
  final String label;
  final String? hint;
  final String? help;

  /// Whether the user can save an empty name, to go back to the default one.
  final bool canBeEmpty;

  const RenameDialog({
    super.key,
    required this.name,
    required this.label,
    this.hint,
    this.help,
    this.canBeEmpty = false,
  });

  @override
  State<RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<RenameDialog> {
  late final nameController = TextEditingController(text: widget.name)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.name?.length ?? 0,
    );

  String get name => nameController.text.trim();

  bool get canSave => widget.canBeEmpty || name.isNotEmpty;

  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

  void save() {
    if (!canSave) return;
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n.rename),
      content: TextField(
        controller: nameController,
        autofocus: true,
        decoration: InputDecoration(
          labelText: widget.label,
          hintText: widget.hint,
          helperText: widget.help,
          helperMaxLines: 4,
        ),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(onPressed: canSave ? save : null, child: Text(l10n.save)),
      ],
    );
  }
}
