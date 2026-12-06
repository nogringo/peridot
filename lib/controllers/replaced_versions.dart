import 'dart:async';

import 'package:dostr_core/dostr_core.dart';
import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/event_lookup.dart';
import 'package:peridot/controllers/request_log.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/utils/nostr_kinds.dart';

/// Keeps with each request to sign a replaceable event the version that event
/// replaces, see [BunkerRequest.replaced].
///
/// It looks the version up as the request comes: once a rule signs the event,
/// the app may publish it before the relays answer.
class ReplacedVersions {
  final Bunker _bunker;
  final RequestLog _requestLog;
  final CurrentEventLookup _lookUp;

  /// Completes once each request looked up is in the log, by key.
  final _logged = <String, Completer<void>>{};

  ReplacedVersions(this._bunker, this._requestLog, this._lookUp);

  /// [request] came, its app deciding it now.
  Future<void> received(AppRequest request) async {
    final app = _bunker.getApp(request);
    if (request.command != Nip46Commands.signEvent || app == null) return;
    // a refused event replaces nothing
    if (_bunker.decide(request)?.isAllowed == false) return;

    final Nip01Event event;
    try {
      // without a date, dated now, before it is signed
      event = eventToSign(request.params.first, pubkey: app.userPubkey);
    } catch (_) {
      // the bunker cannot sign it either
      return;
    }
    if (!isReplaceableKind(event.kind)) return;

    final key = request.key;
    final logged = _logged[key] = Completer<void>();
    try {
      final lookup = await _lookUp(
        event.kind,
        app.userPubkey,
        dTag: isAddressableKind(event.kind) ? dTagOf(event.tags) : null,
        before: event.createdAt,
      );
      if (lookup is EventUnavailable) return;
      // a request whose app is gone, or stopped waiting, is never logged
      await logged.future.timeout(const Duration(minutes: 1));
      await _requestLog.keepReplaced(key, lookup);
    } on TimeoutException {
      return;
    } finally {
      if (identical(_logged[key], logged)) _logged.remove(key);
    }
  }

  /// The request of [key] is now in the log.
  void logged(String key) {
    final logged = _logged[key];
    if (logged != null && !logged.isCompleted) logged.complete();
  }
}
