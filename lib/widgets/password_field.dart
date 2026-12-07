import 'package:material_ui/material_ui.dart';
import 'package:peridot/l10n/app_localizations.dart';

/// A password, hidden until the user asks to see it.
class PasswordField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String? helperText;
  final String? errorText;
  final bool enabled;
  final VoidCallback? onSubmitted;

  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.helperText,
    this.errorText,
    this.enabled = true,
    this.onSubmitted,
  });

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _isVisible = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return TextField(
      controller: widget.controller,
      enabled: widget.enabled,
      obscureText: !_isVisible,
      autocorrect: false,
      enableSuggestions: false,
      onSubmitted: (_) => widget.onSubmitted?.call(),
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: widget.helperText,
        helperMaxLines: 3,
        errorText: widget.errorText,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        suffixIcon: IconButton(
          onPressed: () => setState(() => _isVisible = !_isVisible),
          tooltip: _isVisible ? l10n.hidePassword : l10n.showPassword,
          icon: Icon(_isVisible ? Icons.visibility_off : Icons.visibility),
        ),
      ),
    );
  }
}
