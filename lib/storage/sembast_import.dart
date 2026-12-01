import 'package:peridot/storage/app_storage.dart';
import 'package:peridot/storage/setting_keys.dart';

const _mainStore = '_main';

/// Replays the rows of the sembast database of Peridot 1.6 and older, oldest
/// first.
AppData dataFromSembast(Iterable<Object?> rows) {
  final stores = <String, Map<String, Object?>>{};
  for (final row in rows) {
    if (row is! Map) continue;
    final key = row['key'];
    if (key is! String) continue;

    final storeName = row['store'];
    final store = stores.putIfAbsent(
      storeName is String ? storeName : _mainStore,
      () => {},
    );
    // sembast_web marks a deletion with 1, the io file with true
    if (row['deleted'] == true || row['deleted'] == 1) {
      store.remove(key);
    } else {
      store[key] = row['value'];
    }
  }

  final main = stores[_mainStore] ?? const {};
  final apps = stores['apps'];
  return (
    settings: {
      for (final key in const [
        SettingKeys.defaultBunkerRelays,
        SettingKeys.usersPubkeys,
        SettingKeys.appLastUsed,
      ])
        if (main.containsKey(key)) key: main[key],
      if (apps != null) SettingKeys.apps: apps.values.toList(),
    },
    requests: [
      for (final request in (stores['requests'] ?? const {}).values)
        if (request is Map<String, dynamic>) request,
    ],
  );
}
