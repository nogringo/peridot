import 'dart:convert';

import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/utils/describe_rule.dart';
import 'package:peridot/utils/json_lines.dart';
import 'package:peridot/utils/rule_risk.dart';
import 'package:peridot/widgets/rule_dialog.dart';

class RequestController extends Controller {
  final Repository repository;
  BunkerRequest? request;
  bool isLoading = true;

  /// The event to sign of a `sign_event` request, as the app sent it, null for
  /// other commands.
  Map<String, dynamic>? event;

  bool _signedWithoutClientTag = false;

  /// The raw message indented for reading, null when it was not kept.
  List<CodeLine>? rawLines;

  bool isRawCopied = false;
  bool isIdCopied = false;

  /// How the lookup of the profile or the follow list a pending kind 0 or 3
  /// replaces ended, null while it runs, see [comparesProfile] and
  /// [comparesFollows].
  EventLookup? currentLookup;

  /// The text a decryption gives the app, see [Bunker.previewDecryption].
  String? plainText;

  /// The key of the account cannot decrypt the text of a decryption.
  bool cannotDecrypt = false;

  App? get app => repository.bunker.appWithId(request!.appId);

  bool get isRequestPending => request!.status == BunkerRequestStatus.pending;
  bool get isRequestBlocked => request!.status == BunkerRequestStatus.blocked;
  bool get isRequestProcessed =>
      request!.status == BunkerRequestStatus.processed;

  /// The bunker answers these commands without looking at the rules.
  bool get canCreateRule => switch (request!.originalRequest.command) {
    Nip46Commands.switchRelays || Nip46Commands.logout => false,
    _ => true,
  };

  int? get eventKind => switch (event?['kind']) {
    final int kind => kind,
    _ => null,
  };

  /// A deletion or a request to vanish, which relays carry out for good.
  bool get erases => eventKind == 5 || eventKind == 62;

  String get eventContent => switch (event?['content']) {
    final String content => content,
    _ => '',
  };

  List<List<String>> get eventTags => switch (event?['tags']) {
    final List tags => [
      for (final tag in tags)
        if (tag is List && tag.isNotEmpty) [for (final value in tag) '$value'],
    ],
    _ => const [],
  };

  DateTime? get eventCreatedAt => switch (event?['created_at']) {
    final int seconds => DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
    _ => null,
  };

  /// How much later than the request came the event is dated, negative when
  /// earlier, null within an hour: relays keep the version of a replaceable
  /// event dated last, so a date far off can leave it unseen or shut out the
  /// next ones.
  Duration? get eventDateGap {
    final createdAt = eventCreatedAt;
    if (createdAt == null) return null;
    final gap = createdAt.difference(request!.date);
    return gap.abs() > const Duration(hours: 1) ? gap : null;
  }

  /// A kind 0 to sign shows what it changes in the profile of the account.
  bool get comparesProfile => eventKind == 0 && _comparesWithCurrent;

  /// A kind 3 to sign shows the follows it adds and removes.
  bool get comparesFollows => eventKind == 3 && _comparesWithCurrent;

  /// Only while the request waits: once answered, the event of the account may
  /// already be this one.
  bool get _comparesWithCurrent => isRequestPending && app != null;

  /// The fields of the profile a kind 0 to sign replaces, empty when the
  /// account has none, null while unknown.
  Map? get profileBefore => switch (currentLookup) {
    EventFound(:final event) => switch (_tryDecode(event.content)) {
      final Map fields => fields,
      _ => const {},
    },
    EventNotFound() => const {},
    _ => null,
  };

  bool get hasClientTag => eventTags.any(isClientTag);

  /// The signed event leaves out the client tags of [event]. A pending request
  /// follows [App.removeClientTag] as it is now, since the bunker applies it at
  /// signing.
  bool get removesClientTag => switch (request!.status) {
    BunkerRequestStatus.pending => app?.removeClientTag ?? false,
    BunkerRequestStatus.processed => _signedWithoutClientTag,
    BunkerRequestStatus.blocked => false,
  };

  /// [App.removeClientTag] can change from here while the request waits.
  bool get canChangeClientTag => hasClientTag && isRequestPending;

  /// The id the event has once signed, when it already has a date.
  String? get eventId {
    // Without a date the event is dated when signed, so its id is not known yet.
    if (eventCreatedAt == null) return null;
    final userPubkey = app?.userPubkey;
    if (userPubkey == null) return null;
    final original = request!.originalRequest;
    // a processed request already holds the event as signed
    final signed = isRequestPending && removesClientTag
        ? original.withoutClientTag()
        : original;
    try {
      return eventToSign(signed.params.first, pubkey: userPubkey).id;
    } catch (_) {
      return null;
    }
  }

  /// The other party of an encryption or a decryption, see [Rule.pubkey].
  String? get otherParty => switch (request!.originalRequest) {
    Nip46Request(
      command: Nip46Commands.nip04Encrypt ||
          Nip46Commands.nip04Decrypt ||
          Nip46Commands.nip44Encrypt ||
          Nip46Commands.nip44Decrypt,
      params: [final pubkey, _, ...],
    )
        when isHexKey(pubkey) =>
      pubkey,
    _ => null,
  };

  bool get encrypts => switch (request!.originalRequest.command) {
    Nip46Commands.nip04Encrypt || Nip46Commands.nip44Encrypt => true,
    _ => false,
  };

  /// The text to encrypt or to decrypt with [otherParty].
  String get cipherText => request!.originalRequest.params[1];

  RequestController(this.repository, String requestKey) {
    _loadRequest(requestKey);
  }

  Future<void> _loadRequest(String requestKey) async {
    request = await repository.requestLog.get(requestKey);
    final original = request?.originalRequest;
    event = _decodeEvent(original, asSent: true);
    _signedWithoutClientTag =
        request?.status == BunkerRequestStatus.processed &&
        hasClientTag &&
        !_hasClientTag(_decodeEvent(original));
    rawLines = _rawLines(original?.raw);
    await _previewDecryption();
    isLoading = false;
    update();
    if (comparesProfile || comparesFollows) await _lookUpCurrent();
  }

  Future<void> _lookUpCurrent() async {
    final fetcher = comparesProfile
        ? repository.metadataFetcher
        : repository.contactListFetcher;
    currentLookup = await fetcher.lookup(app!.userPubkey);
    update();
  }

  static Object? _tryDecode(String json) {
    try {
      return jsonDecode(json);
    } on FormatException {
      return null;
    }
  }

  Future<void> _previewDecryption() async {
    final original = request?.originalRequest;
    if (original == null) return;
    try {
      plainText = await repository.bunker.previewDecryption(original);
    } catch (_) {
      cannotDecrypt = true;
    }
  }

  /// The event to sign that [request] holds, or with [asSent] the one in the
  /// message the app sent, when it was kept.
  static Map<String, dynamic>? _decodeEvent(
    Nip46Request? request, {
    bool asSent = false,
  }) {
    if (request?.command != Nip46Commands.signEvent) return null;
    try {
      final params = switch (asSent ? request!.raw : null) {
        final raw? => (jsonDecode(raw) as Map)['params'] as List,
        null => request!.params,
      };
      return jsonDecode(params.first as String) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static bool _hasClientTag(Map<String, dynamic>? event) =>
      switch (event?['tags']) {
        final List tags => tags.any((tag) => tag is List && isClientTag(tag)),
        _ => false,
      };

  /// Also unfolds the params that hold JSON, such as the event to sign,
  /// which NIP-46 sends as a string.
  static List<CodeLine>? _rawLines(String? raw) {
    if (raw == null) return null;
    try {
      final message = jsonDecode(raw);
      if (message case {'params': final List params}) {
        message['params'] = [for (final param in params) _unfold(param)];
      }
      return jsonLines(message);
    } on FormatException {
      return [CodeLine(raw)];
    }
  }

  static Object? _unfold(Object? param) {
    if (param is! String) return param;
    try {
      return switch (jsonDecode(param)) {
        final Map json => json,
        final List json => json,
        _ => param,
      };
    } on FormatException {
      return param;
    }
  }

  void removeClientTagChange(bool value) {
    repository.bunker.updateApp(app!.copyWith(removeClientTag: value));
    update();
  }

  Future<void> copyRaw() async {
    if (isRawCopied) return;
    await _copy(
      request!.originalRequest.raw!,
      (isCopied) => isRawCopied = isCopied,
    );
  }

  Future<void> copyEventId() async {
    if (isIdCopied) return;
    await _copy(eventId!, (isCopied) => isIdCopied = isCopied);
  }

  /// Copies [text], its button showing a check for 2 seconds.
  Future<void> _copy(String text, void Function(bool) markCopied) async {
    await Clipboard.setData(ClipboardData(text: text));
    markCopied(true);
    update();
    await Future.delayed(Duration(seconds: 2));
    markCopied(false);
    update();
  }

  void allowOnce(BuildContext context) {
    Navigator.pop(context);

    repository.bunker.processRequest(
      request!.originalRequest,
      decision: RequestDecision.user,
    );
  }

  void rejectOnce(BuildContext context) {
    Navigator.pop(context);

    repository.bunker.rejectRequest(
      request!.originalRequest,
      decision: RequestDecision.user,
    );
  }

  /// Opens the editor of a new rule, filled with the values of the request.
  Future<void> createRule(BuildContext context) async {
    final original = request!.originalRequest;
    final rule = await RuleDialog.show(
      context,
      rule: askIfRisky(Rule.forRequest(original)),
      isNew: true,
      app: this.app,
    );
    final app = this.app;
    if (rule == null || app == null || !context.mounted) return;

    repository.bunker.setRule(app: app, rule: rule);
    final edited = this.app!;
    final answersThis =
        isRequestPending && edited.isEnabled && edited.decide(original) != null;
    if (answersThis) Navigator.pop(context);
    await repository.answerPendingRequests(edited, rule);
  }

  Future<void> deleteRequest(BuildContext context) async {
    Navigator.pop(context);

    await repository.requestLog.delete([request!.key]);
  }
}
