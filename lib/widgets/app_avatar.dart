import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/widgets/profile.dart';

/// The picture of the app, see [Repository.appImages], or its initial, with
/// the picture of its account in a corner when the user has several accounts.
class AppAvatar extends StatelessWidget {
  final App app;

  const AppAvatar({super.key, required this.app});

  @override
  Widget build(BuildContext context) {
    final repository = Repository.of(context);
    final avatar = ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final image = repository.appImages[app.id];
        return CirclePicture(
          image: image == null ? null : MemoryImage(image),
          placeholder: PubkeyPlaceholder(
            pubkey: switch (app.connection) {
              Nip46Connection(:final appPubkey) => appPubkey,
              Nip55Connection(:final package) =>
                sha256.convert(utf8.encode(package)).toString(),
            },
            name: app.name,
          ),
        );
      },
    );
    if (repository.usersPubkeys.length < 2) return avatar;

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
