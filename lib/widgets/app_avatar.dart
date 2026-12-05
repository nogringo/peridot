import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/widgets/profile.dart';

/// The initial of the app, with the picture of its account in a corner when
/// the user has several accounts.
class AppAvatar extends StatelessWidget {
  final App app;

  const AppAvatar({super.key, required this.app});

  @override
  Widget build(BuildContext context) {
    final avatar = CircleAvatar(
      child: ClipOval(
        child: AspectRatio(
          aspectRatio: 1,
          child: PubkeyPlaceholder(pubkey: app.appPubkey, name: app.name),
        ),
      ),
    );
    if (Repository.of(context).usersPubkeys.length < 2) return avatar;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        avatar,
        Positioned(
          right: -4,
          bottom: -4,
          child: Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              shape: BoxShape.circle,
            ),
            child: ProfilePicture(pubkey: app.userPubkey, radius: 9),
          ),
        ),
      ],
    );
  }
}
