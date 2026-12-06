import 'dart:typed_data';

import 'package:dostr_fetchers/dostr_fetchers.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/models/bunker_request.dart';
import 'package:peridot/storage/setting_keys.dart';

/// Everything an [AppStorage] keeps, to fill a new one.
typedef AppData = ({
  Map<String, Object?> settings,
  List<Map<String, dynamic>> requests,
});

/// Where Peridot keeps its data. The settings are few and read whole at
/// startup. The requests stay on disk and are queried as screens need them.
abstract interface class AppStorage {
  Future<Map<String, Object?>> readSettings();

  Future<void> writeSettings(Map<String, Object?> values);

  // Often, another kept request signed the version that a request replaced.
  // The request then keeps only a link to it, see [linkedJson], which the
  // storage follows when it reads the request, and turns into a copy before
  // the other one goes.

  /// The request of [BunkerRequest.key].
  Future<BunkerRequest?> getRequest(String key);

  /// Adds [request], or replaces the one with its key.
  Future<void> putRequest(BunkerRequest request);

  /// Saves what [change] makes of the request of [key], null when there is
  /// none, in one transaction: no other write comes between. Saves nothing
  /// when [change] returns null.
  Future<void> updateRequest(
    String key,
    BunkerRequest? Function(BunkerRequest? request) change,
  );

  /// The requests matching [query], the newest first, without the versions
  /// they replaced, see [BunkerRequest.replaced].
  Future<List<BunkerRequest>> findRequests(
    RequestQuery query, {
    int offset = 0,
    int? limit,
  });

  Future<int> countRequests(RequestQuery query);

  Future<void> deleteRequests(Iterable<String> keys);

  Future<void> deleteRequestsWhere(RequestQuery query);

  /// The pictures of the apps, by [App.id]. One small picture an app, read
  /// whole at startup like the settings.
  Future<Map<String, Uint8List>> readAppImages();

  /// Adds the picture of the app [appId], or replaces it.
  Future<void> putAppImage(String appId, Uint8List image);

  Future<void> deleteAppImages(Iterable<String> appIds);

  Future<void> close();
}

/// Matches every request when empty.
class RequestQuery {
  /// See [BunkerRequest.appId].
  final String? appId;
  final BunkerRequestStatus? status;

  /// Such as `sign_event:1`, see [Nip46Request.commandString].
  final String? command;

  const RequestQuery({this.appId, this.status, this.command});
}

/// The apps kept in [settings] that this version can read.
List<App> appsIn(Map<String, Object?> settings) => [
  for (final json in settings[SettingKeys.apps] as List? ?? const [])
    ?_readApp(json),
];

App? _readApp(Object? json) {
  try {
    return App.fromJson(json as Map<String, dynamic>);
  } catch (_) {
    return null;
  }
}

/// The requests of [data] this version can read: an older one may have saved
/// some in another shape.
Iterable<BunkerRequest> readableRequests(AppData data) sync* {
  final apps = appsIn(data.settings);
  for (final json in data.requests) {
    final BunkerRequest request;
    try {
      request = BunkerRequest.fromJson(json, apps: apps);
    } catch (_) {
      continue;
    }
    yield request;
  }
}

/// The id of the version [request] replaced, see [BunkerRequest.replaced].
String? replacedIdOf(BunkerRequest request) => switch (request.replaced) {
  EventFound(:final event) => event.id,
  _ => null,
};

/// [request] without the content and the tags of the version it replaced,
/// for [followLink] to take from the request that signed it.
Map<String, dynamic> linkedJson(BunkerRequest request) {
  final json = request.toJson();
  (json['replaced']['event'] as Map)
    ..remove('content')
    ..remove('tags');
  return json;
}

/// The request of [json], made by [linkedJson], with the version it replaced,
/// which [signer] signed.
BunkerRequest followLink(Map<String, dynamic> json, BunkerRequest signer) {
  final link = json['replaced']['event'] as Map<String, dynamic>;
  final signed = eventToSign(
    signer.originalRequest.params.first,
    pubkey: link['pubkey'],
  );
  link.addAll({'content': signed.content, 'tags': signed.tags});
  return BunkerRequest.fromJson(json);
}

/// [Nip46Request.commandString], or the bare method when the event to sign
/// cannot be read, which only an imported request can hold.
String commandOf(BunkerRequest request) {
  final original = request.originalRequest;
  try {
    return original.commandString;
  } catch (_) {
    return original.command.method;
  }
}
