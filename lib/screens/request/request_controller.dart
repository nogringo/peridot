import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/utils/json_lines.dart';
import 'package:peridot/widgets/rule_dialog.dart';

class RequestController extends Controller {
  BunkerRequest? request;
  bool isLoading = true;

  /// The event to sign of a `sign_event` request, null for other commands.
  Map<String, dynamic>? event;

  /// The id the event will have once signed, when it already has a date.
  String? eventId;

  /// The raw message indented for reading, null when it was not kept.
  List<CodeLine>? rawLines;

  bool isRawCopied = false;

  App? get app => Repository.bunker.apps
      .where((app) => app.appPubkey == request!.originalRequest.appPubkey)
      .firstOrNull;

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

  RequestController(String requestId) {
    _loadRequest(requestId);
  }

  Future<void> _loadRequest(String requestId) async {
    request = await Repository.to.requestLog.get(requestId);
    event = _decodeEvent(request?.originalRequest);
    eventId = _eventId();
    rawLines = _rawLines(request?.originalRequest.raw);
    isLoading = false;
    update();
  }

  static Map<String, dynamic>? _decodeEvent(Nip46Request? request) {
    if (request?.command != Nip46Commands.signEvent) return null;
    try {
      return jsonDecode(request!.params.first) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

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

  String? _eventId() {
    // Without a date the event is dated when signed, so its id is not known yet.
    if (eventCreatedAt == null) return null;
    final userPubkey = app?.userPubkey;
    if (userPubkey == null) return null;
    try {
      return eventToSign(
        request!.originalRequest.params.first,
        pubkey: userPubkey,
      ).id;
    } catch (_) {
      return null;
    }
  }

  Future<void> copyRaw() async {
    if (isRawCopied) return;
    await Clipboard.setData(ClipboardData(text: request!.originalRequest.raw!));
    isRawCopied = true;
    update();
    await Future.delayed(Duration(seconds: 2));
    isRawCopied = false;
    update();
  }

  void allowOnce(BuildContext context) {
    Navigator.pop(context);

    Repository.bunker.processRequest(
      request!.originalRequest,
      decision: RequestDecision.user,
    );
  }

  void rejectOnce(BuildContext context) {
    Navigator.pop(context);

    Repository.bunker.rejectRequest(
      request!.originalRequest,
      decision: RequestDecision.user,
    );
  }

  /// Opens the editor of a new rule, filled with the values of the request.
  Future<void> createRule(BuildContext context) async {
    final original = request!.originalRequest;
    final rule = await showDialog<Rule>(
      context: context,
      builder: (_) => RuleDialog(
        rule: Rule.forRequest(original),
        isNew: true,
        appName: this.app?.name,
      ),
    );
    final app = this.app;
    if (rule == null || app == null || !context.mounted) return;

    Repository.bunker.setRule(app: app, rule: rule);
    final edited = this.app!;
    final answersThis =
        isRequestPending && edited.isEnabled && edited.decide(original) != null;
    if (answersThis) Navigator.pop(context);
    await Repository.to.answerPendingRequests(edited, rule);
  }

  Future<void> deleteRequest(BuildContext context) async {
    Navigator.pop(context);

    await Repository.to.requestLog.delete([request!.originalRequest.id]);
  }
}
