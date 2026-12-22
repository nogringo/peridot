import 'package:flutter/foundation.dart';

const appTitle = "Peridot";
const lowerCaseAppTitle = "Peridot";
const repositoryUrl = 'https://github.com/nogringo/peridot';
const issuesUrl = '$repositoryUrl/issues';
const latestReleaseUrl = '$repositoryUrl/releases/latest';
const latestReleaseApiUrl =
    'https://api.github.com/repos/nogringo/peridot/releases/latest';
const storageName = "${StorageKeys.secureStoragePrefix}peridot_data";

/// The sembast database of Peridot 1.6 and older, imported once into [storageName], then deleted.
const sembastDatabaseName =
    "${StorageKeys.secureStoragePrefix}$lowerCaseAppTitle";

/// Where a remote signer answers a nostrconnect:// link.
const nostrConnectRelays = [
  'wss://promenade.fiatjaf.com',
  'wss://relay.ditto.pub',
  'wss://relay.primal.net',
];

class StorageKeys {
  static const secureStoragePrefix = kDebugMode ? "dev_" : "";
  static const privateKeys = "${secureStoragePrefix}private_keys";
  static const signerAccounts = "${secureStoragePrefix}signer_accounts";
}
