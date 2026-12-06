import 'package:flutter/foundation.dart';
import 'package:peridot/storage/secure_storage.dart';

class SystemSettingsController {
  final isTorEnabled = ValueNotifier(false);

  SystemSettingsController() {
    _loadTorPreference();
  }

  Future<void> _loadTorPreference() async {
    final savedPref = await secureStorage.read(key: 'tor_enabled');
    isTorEnabled.value = savedPref == 'true';
  }

  Future<void> setTorEnabled(bool enabled) async {
    isTorEnabled.value = enabled;
    await secureStorage.write(key: 'tor_enabled', value: enabled.toString());
  }
}
