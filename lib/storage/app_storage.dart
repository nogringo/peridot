import 'dart:typed_data';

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

  /// The requests matching [query], the newest first.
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
