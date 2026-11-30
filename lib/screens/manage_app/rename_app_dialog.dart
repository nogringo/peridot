import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';

/// Pops with the new, trimmed name, or with null when cancelled.
class RenameAppDialog extends StatefulWidget {
  final String? name;

  const RenameAppDialog({super.key, this.name});

  @override
  State<RenameAppDialog> createState() => _RenameAppDialogState();
}

class _RenameAppDialogState extends State<RenameAppDialog> {
  late final nameController = TextEditingController(text: widget.name)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.name?.length ?? 0,
    );

  String get name => nameController.text.trim();

  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

  void save() {
    if (name.isEmpty) return;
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
          labelText: l10n.appName,
          hintText: l10n.enterAppName,
        ),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: name.isEmpty ? null : save,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
