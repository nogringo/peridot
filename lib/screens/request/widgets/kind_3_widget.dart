import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:dostr_nip19/dostr_nip19.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/widgets/profile.dart';
import 'package:peridot/l10n/app_localizations.dart';

Color _followChangeColor(BuildContext context, {required bool isAdded}) {
  final theme = Theme.of(context);
  if (!isAdded) return theme.colorScheme.error;
  return theme.brightness == Brightness.light
      ? Colors.green.shade800
      : Colors.green.shade300;
}

/// The accounts the `p` tags of [tags] follow.
Set<String> followsOf(List<List<String>> tags) => {
  for (final tag in tags)
    if (tag case ['p', final pubkey, ...]) pubkey,
};

/// The follows a kind 3 to sign adds and removes, once [current], the lookup
/// of the follow list it replaces, ended.
class Kind3Widget extends StatelessWidget {
  final Set<String> follows;
  final EventLookup? current;

  const Kind3Widget({super.key, required this.follows, required this.current});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final before = switch (current) {
      EventFound(:final event) => followsOf(event.tags),
      EventNotFound() => const <String>{},
      _ => null,
    };

    if (before != null) {
      return FollowChangesView(
        addedFollows: follows.difference(before),
        removedFollows: before.difference(follows),
      );
    }
    if (current == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Text(
        l10n.unableToLoadFollows,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    );
  }
}

class FollowChangesView extends StatelessWidget {
  final Set<String> addedFollows;
  final Set<String> removedFollows;

  const FollowChangesView({
    super.key,
    required this.addedFollows,
    required this.removedFollows,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    if (addedFollows.isEmpty && removedFollows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          l10n.noFollowChanges,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (addedFollows.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child: Row(
              children: [
                Icon(
                  Icons.person_add,
                  color: _followChangeColor(context, isAdded: true),
                  size: 20,
                ),
                SizedBox(width: 8),
                Text(
                  l10n.addingFollowsCount(addedFollows.length),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: _followChangeColor(context, isAdded: true),
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          ...addedFollows.map(
            (pubkey) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _FollowCard(pubkey: pubkey, isAdded: true),
            ),
          ),
        ],
        if (removedFollows.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child: Row(
              children: [
                Icon(
                  Icons.person_remove,
                  color: _followChangeColor(context, isAdded: false),
                  size: 20,
                ),
                SizedBox(width: 8),
                Text(
                  l10n.removingFollowsCount(removedFollows.length),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: _followChangeColor(context, isAdded: false),
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          ...removedFollows.map(
            (pubkey) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _FollowCard(pubkey: pubkey, isAdded: false),
            ),
          ),
        ],
      ],
    );
  }
}

class _FollowCard extends StatelessWidget {
  final String pubkey;
  final bool isAdded;

  const _FollowCard({required this.pubkey, required this.isAdded});

  @override
  Widget build(BuildContext context) {
    final color = _followChangeColor(context, isAdded: isAdded);
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: color.withValues(alpha: 0.3)),
        borderRadius: BorderRadius.circular(12),
        color: color.withValues(alpha: 0.05),
      ),
      child: ListTile(
        leading: ProfilePicture(pubkey: pubkey, radius: 20),
        title: ProfileName(
          pubkey: pubkey,
          style: Theme.of(context).textTheme.bodyLarge
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(Npub(pubkey).encode(), overflow: TextOverflow.ellipsis),
      ),
    );
  }
}
