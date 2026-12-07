import 'package:flutter/foundation.dart';
import 'package:peridot/bunker/bunker.dart';
import 'package:peridot/controllers/repository.dart';
import 'package:peridot/services/android_signer.dart';
import 'package:peridot/storage/secure_storage.dart';

/// Keeps Peridot running on Android once it is closed, while an app needs its
/// relays.
class BackgroundService {
  /// Null where Peridot cannot run in the background, or does so by itself.
  static BackgroundService? to;

  static const _enabledKey = 'run_in_background';

  final Repository repository;

  final isEnabled = ValueNotifier(true);

  bool? _wasNeeded;

  BackgroundService(this.repository);

  Future<BackgroundService> init() async {
    isEnabled.value = await secureStorage.read(key: _enabledKey) != 'false';
    repository.bunker.changes.listen((_) => _update());
    await _update();
    return this;
  }

  Future<void> setEnabled(bool enabled) async {
    isEnabled.value = enabled;
    await _update();
    await secureStorage.write(key: _enabledKey, value: '$enabled');
  }

  Future<void> _update() async {
    final isNeeded =
        isEnabled.value &&
        repository.bunker.apps.any(
          (app) => app.isEnabled && app.connection is Nip46Connection,
        );
    if (isNeeded == _wasNeeded) return;
    _wasNeeded = isNeeded;
    await AndroidSigner.runInBackground(isNeeded);
  }
}
