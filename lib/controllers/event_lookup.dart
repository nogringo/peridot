import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';

/// How the lookup of the newest [kind] event of [pubkey], named [dTag] if
/// addressable, ended. With [before], the newest dated before it, of the
/// versions the relays give.
typedef CurrentEventLookup = Future<EventLookup> Function(
  int kind,
  String pubkey, {
  String? dTag,
  int? before,
});

/// Asks the relays at each lookup, with a new fetcher: one kept reuses for
/// minutes what it found, and misses a version signed since.
CurrentEventLookup freshEventLookup(
  RelayReqs reqs, {
  Nip65Fetcher? nip65Fetcher,
  List<RelayUrl>? relays,
}) => (kind, pubkey, {dTag, before}) async {
  final fetcher = OutboxFetcher(
    reqs: reqs,
    kind: kind,
    dTag: dTag,
    nip65Fetcher: nip65Fetcher,
    relays: relays,
    // one pubkey a fetcher, nothing to batch
    batchWindow: Duration.zero,
  );
  if (before == null) return fetcher.lookup(pubkey);

  // a relay that already holds a newer version gives it instead
  Nip01Event? older;
  await for (final version in fetcher.watch(pubkey)) {
    if (version.createdAt < before) older = version;
  }
  if (older != null) return EventFound(older);
  return switch (await fetcher.lookup(pubkey)) {
    EventFound() => const EventUnavailable('every version is newer'),
    final lookup => lookup,
  };
};
