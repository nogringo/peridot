import 'dart:convert';

import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:dostr_nip19/dostr_nip19.dart';
import 'package:dostr_string_color/dostr_string_color.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/controllers/repository.dart';

class Profile {
  final String? name;
  final String? picture;

  const Profile({this.name, this.picture});

  factory Profile.fromContent(String content) {
    final Object? decoded;
    try {
      decoded = jsonDecode(content);
    } on FormatException {
      return const Profile();
    }
    if (decoded is! Map) return const Profile();
    final json = decoded;

    String? field(String key) {
      final value = json[key];
      return value is String && value.trim().isNotEmpty ? value.trim() : null;
    }

    return Profile(
      name: field('display_name') ?? field('name'),
      picture: field('picture'),
    );
  }
}

Future<Profile?> loadProfile(MetadataFetcher fetcher, String pubkey) async {
  final event = await fetcher.fetch(pubkey);
  return event == null ? null : Profile.fromContent(event.content);
}

String shortNpub(String pubkey) {
  final npub = Npub(pubkey).encode();
  return '${npub.substring(0, 10)}...${npub.substring(npub.length - 4)}';
}

/// Builds with the profile of [pubkey], under the name the user gave it if any,
/// see [Repository.accountNames].
class ProfileBuilder extends StatefulWidget {
  final String pubkey;
  final Widget Function(BuildContext context, Profile? profile) builder;

  const ProfileBuilder({
    super.key,
    required this.pubkey,
    required this.builder,
  });

  @override
  State<ProfileBuilder> createState() => _ProfileBuilderState();
}

class _ProfileBuilderState extends State<ProfileBuilder> {
  late Future<Profile?> _profile = _load();

  Future<Profile?> _load() =>
      loadProfile(Repository.of(context).metadataFetcher, widget.pubkey);

  @override
  void didUpdateWidget(ProfileBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pubkey != widget.pubkey) {
      _profile = _load();
    }
  }

  Profile? _named(Profile? profile) {
    final name = Repository.of(context).accountNames[widget.pubkey];
    return name == null
        ? profile
        : Profile(name: name, picture: profile?.picture);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Repository.of(context),
      builder: (context, _) => FutureBuilder(
        future: _profile,
        builder: (context, snapshot) =>
            widget.builder(context, _named(snapshot.data)),
      ),
    );
  }
}

class ProfilePicture extends StatelessWidget {
  final String pubkey;
  final double? radius;

  const ProfilePicture({super.key, required this.pubkey, this.radius});

  @override
  Widget build(BuildContext context) {
    return ProfileBuilder(
      pubkey: pubkey,
      builder: (context, profile) {
        final picture = profile?.picture;
        return CirclePicture(
          image: picture == null ? null : NetworkImage(picture),
          placeholder: PubkeyPlaceholder(pubkey: pubkey, name: profile?.name),
          radius: radius,
        );
      },
    );
  }
}

/// [image] in a circle, [placeholder] while it loads or when it cannot.
class CirclePicture extends StatelessWidget {
  final ImageProvider? image;
  final Widget placeholder;
  final double? radius;

  const CirclePicture({
    super.key,
    required this.image,
    required this.placeholder,
    this.radius,
  });

  @override
  Widget build(BuildContext context) {
    final image = this.image;
    return CircleAvatar(
      radius: radius,
      child: ClipOval(
        child: AspectRatio(
          aspectRatio: 1,
          child: image == null
              ? placeholder
              : Image(
                  image: image,
                  fit: BoxFit.cover,
                  frameBuilder: (context, child, frame, _) =>
                      frame == null ? placeholder : child,
                  errorBuilder: (context, error, stackTrace) => placeholder,
                ),
        ),
      ),
    );
  }
}

/// The initial of [name] on a color drawn from [pubkey].
class PubkeyPlaceholder extends StatelessWidget {
  final String pubkey;
  final String? name;

  const PubkeyPlaceholder({super.key, required this.pubkey, this.name});

  @override
  Widget build(BuildContext context) {
    final color = StringColor.fromHex(pubkey);
    final background = Color.fromARGB(255, color.red, color.green, color.blue);
    final textColor =
        ThemeData.estimateBrightnessForColor(background) == Brightness.dark
        ? Colors.white
        : Colors.black87;

    return ColoredBox(
      color: background,
      child: Center(
        child: LayoutBuilder(
          builder: (context, constraints) => Text(
            name?.trim().characters.firstOrNull?.toUpperCase() ?? '',
            style: TextStyle(
              color: textColor,
              fontWeight: FontWeight.bold,
              fontSize: constraints.maxHeight > 0
                  ? constraints.maxHeight * 0.4
                  : 16,
            ),
          ),
        ),
      ),
    );
  }
}

class ProfileName extends StatelessWidget {
  final String pubkey;
  final TextStyle? style;

  const ProfileName({super.key, required this.pubkey, this.style});

  @override
  Widget build(BuildContext context) {
    return ProfileBuilder(
      pubkey: pubkey,
      builder: (context, profile) => Text(
        profile?.name ?? shortNpub(pubkey),
        style: style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
