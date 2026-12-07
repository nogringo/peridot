import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dostr_core/dostr_core.dart';

/// A relay on localhost that speaks enough NIP-01 for the bunker: EVENT, REQ
/// and CLOSE. It does not check signatures.
class MockRelay {
  /// Keeps the ephemeral events too, as a relay that ignores NIP-01 does.
  bool keepsEphemeralEvents = false;

  /// Answers each EVENT with an OK, unlike a relay too slow to.
  bool sendsOk = true;

  HttpServer? _server;
  int? _port;
  final _subscriptions = <WebSocket, Map<String, List<Filter>>>{};
  final _events = <String, Nip01Event>{};

  String get url => "ws://localhost:$_port";

  int get activeSubscriptionCount => _subscriptions.values.fold(
    0,
    (count, subscriptions) => count + subscriptions.length,
  );

  List<Filter> get activeFilters => [
    for (final subscriptions in _subscriptions.values)
      for (final filters in subscriptions.values) ...filters,
  ];

  /// Starts again on the same port after [stopServer].
  Future<void> startServer() async {
    final server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      _port ?? 0,
    );
    _server = server;
    _port = server.port;
    server
        .transform(WebSocketTransformer())
        .listen(_serve, onError: (Object _) {});
  }

  Future<void> stopServer() async {
    for (final socket in [..._subscriptions.keys]) {
      _subscriptions.remove(socket);
      await socket.close();
    }
    _subscriptions.clear();
    await _server?.close(force: true);
  }

  void _serve(WebSocket socket) {
    _subscriptions[socket] = {};
    socket.listen(
      (data) {
        final message = data is String ? jsonDecode(data) : null;
        if (message is! List || message.length < 2) return;

        switch (message[0]) {
          case "EVENT":
            _onEvent(socket, message[1]);
          case "REQ" when message[1] is String:
            _onReq(socket, message[1], message.skip(2));
          case "CLOSE":
            _subscriptions[socket]?.remove(message[1]);
        }
      },
      onDone: () => _subscriptions.remove(socket),
      onError: (Object _) => _subscriptions.remove(socket),
    );
  }

  void _onEvent(WebSocket socket, Object? json) {
    final event = Nip01Event.tryFromJson(json);
    if (event == null) {
      _send(socket, ["NOTICE", "invalid event"]);
      return;
    }
    if (sendsOk) _send(socket, ["OK", event.id, true, ""]);

    if (_events.containsKey(event.id)) return;
    final isEphemeral = event.kind >= 20000 && event.kind < 30000;
    if (keepsEphemeralEvents || !isEphemeral) _events[event.id] = event;

    for (final MapEntry(key: subscriber, value: subscriptions)
        in _subscriptions.entries) {
      for (final MapEntry(key: id, value: filters) in subscriptions.entries) {
        if (filters.any((filter) => _matches(filter, event))) {
          _send(subscriber, ["EVENT", id, event.toJson()]);
        }
      }
    }
  }

  void _onReq(WebSocket socket, String id, Iterable<Object?> json) {
    final filters = [...json.map(Filter.tryFromJson).nonNulls];
    _subscriptions[socket]?[id] = filters;

    final newestFirst = _events.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final stored = <String, Nip01Event>{
      for (final filter in filters)
        for (final event
            in newestFirst
                .where((event) => _matches(filter, event))
                .take(filter.limit ?? newestFirst.length))
          event.id: event,
    };
    for (final event in stored.values) {
      _send(socket, ["EVENT", id, event.toJson()]);
    }
    _send(socket, ["EOSE", id]);
  }

  static bool _matches(Filter filter, Nip01Event event) {
    bool allows(List<Object>? values, Object value) =>
        values == null || values.contains(value);

    return allows(filter.ids, event.id) &&
        allows(filter.authors, event.pubkey) &&
        allows(filter.kinds, event.kind) &&
        event.createdAt >= (filter.since ?? event.createdAt) &&
        event.createdAt <= (filter.until ?? event.createdAt) &&
        (filter.tags ?? {}).entries.every(
          (tagFilter) => event.tags.any(
            (tag) =>
                tag.length > 1 &&
                tag[0] == tagFilter.key &&
                tagFilter.value.contains(tag[1]),
          ),
        );
  }

  void _send(WebSocket socket, List<Object?> message) {
    // readyState stays open after stopServer closes the socket, until the client answers
    if (!_subscriptions.containsKey(socket)) return;
    if (socket.readyState == WebSocket.open) socket.add(jsonEncode(message));
  }
}
