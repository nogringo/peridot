import 'package:flutter/foundation.dart';

const appTitle = "Peridot";
const lowerCaseAppTitle = "Peridot";
const storageName = "${StorageKeys.secureStoragePrefix}peridot_data";

/// The sembast database of Peridot 1.6 and older, imported once into [storageName].
const sembastDatabaseName =
    "${StorageKeys.secureStoragePrefix}$lowerCaseAppTitle";

class StorageKeys {
  static const secureStoragePrefix = kDebugMode ? "dev_" : "";
  static const privateKeys = "${secureStoragePrefix}private_keys";
}
