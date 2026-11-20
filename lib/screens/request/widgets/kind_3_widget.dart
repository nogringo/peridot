import 'dart:convert';

import 'package:dostr_nip19/dostr_nip19.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peridot/widgets/profile.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/l10n/app_localizations.dart';

Color _followChangeColor(BuildContext context, {required bool isAdded}) {
  final theme = Theme.of(context);
  if (!isAdded) return theme.colorScheme.error;
  return theme.brightness == Brightness.light
      ? Colors.green.shade800
      : Colors.green.shade300;
}

class Kind3Widget extends StatefulWidget {
  final String eventJson;
  final String userPubkey;

  const Kind3Widget({
    super.key,
    required this.eventJson,
    required this.userPubkey,
  });

  @override
  State<Kind3Widget> createState() => _Kind3WidgetState();
}

class _Kind3WidgetState extends State<Kind3Widget> {
  Set<String> currentFollows = {};
  Set<String> newFollows = {};
  Set<String> addedFollows = {};
  Set<String> removedFollows = {};
  bool isLoading = true;
  bool hasError = false;

  @override
  void initState() {
    super.initState();
    _loadAndCompare();
  }

  Future<void> _loadAndCompare() async {
    try {
      // Parse the new event
      final Map<String, dynamic> newEventData = jsonDecode(widget.eventJson);
      final tags = newEventData['tags'] as List<dynamic>? ?? [];

      // Extract follows from p tags
      for (final tag in tags) {
        if (tag is List && tag.isNotEmpty && tag[0] == 'p') {
          if (tag.length > 1 && tag[1] is String) {
            newFollows.add(tag[1] as String);
          }
        }
      }

      final current = await Repository.contactListFetcher.fetch(
        widget.userPubkey,
      );
      for (final tag in current?.tags ?? const <List<String>>[]) {
        if (tag.length > 1 && tag[0] == 'p') currentFollows.add(tag[1]);
      }

      // Calculate differences
      addedFollows = newFollows.difference(currentFollows);
      removedFollows = currentFollows.difference(newFollows);

      setState(() {
        isLoading = false;
      });
    } catch (e) {
      setState(() {
        hasError = true;
        isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    if (isLoading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (hasError) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          l10n.unableToLoadFollows,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      );
    }

    return FollowChangesView(
      addedFollows: addedFollows,
      removedFollows: removedFollows,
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
          style: Theme.of(
            context,
          ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(Npub(pubkey).encode(), overflow: TextOverflow.ellipsis),
      ),
    );
  }
}
