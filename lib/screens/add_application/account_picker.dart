import 'package:material_ui/material_ui.dart';
import 'package:peridot/widgets/profile.dart';

/// Picks the account an app signs with.
class AccountPicker extends StatelessWidget {
  final Iterable<String> pubkeys;
  final String selected;
  final ValueChanged<String> onSelected;

  const AccountPicker({
    super.key,
    required this.pubkeys,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final pubkey in pubkeys)
          ListTile(
            leading: ProfilePicture(pubkey: pubkey),
            title: ProfileName(
              pubkey: pubkey,
              style: pubkey == selected ? TextStyle(color: primary) : null,
            ),
            trailing: pubkey == selected
                ? Icon(Icons.check_circle, color: primary)
                : null,
            onTap: pubkey == selected ? null : () => onSelected(pubkey),
          ),
      ],
    );
  }
}
