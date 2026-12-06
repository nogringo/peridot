import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// By default, the plugin erases what Android fails to read: here, the keys of
/// the user.
const secureStorage = FlutterSecureStorage(
  aOptions: AndroidOptions(resetOnError: false),
);

/// Whether [error] means that no Linux keyring answers. The plugin has no code
/// for it, but starts the message with the libsecret function that failed.
bool isKeyringMissing(Object error) =>
    error is PlatformException &&
    (error.message?.startsWith('secret_service_get_sync') ?? false);
