import 'package:material_ui/material_ui.dart';
import 'package:peridot/widgets/border_area_view.dart';
import 'package:peridot/widgets/profile.dart';

/// Picks the account an app signs with, in a [BorderAreaView].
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
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        for (final pubkey in pubkeys)
          Semantics(
            inMutuallyExclusiveGroup: true,
            child: ListTile(
              shape: borderAreaTileShape,
              selected: pubkey == selected,
              selectedColor: colorScheme.onPrimaryContainer,
              selectedTileColor: colorScheme.primaryContainer,
              leading: ProfilePicture(pubkey: pubkey),
              title: ProfileName(pubkey: pubkey),
              trailing: pubkey == selected ? Icon(Icons.check_circle) : null,
              onTap: pubkey == selected ? null : () => onSelected(pubkey),
            ),
          ),
      ],
    );
  }
}
