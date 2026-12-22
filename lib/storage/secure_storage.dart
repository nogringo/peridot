import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// By default, the plugin erases what Android fails to read: here, the keys of
/// the user.
const secureStorage = SequentialSecureStorage(
  aOptions: AndroidOptions(resetOnError: false),
);

/// Writes one value at a time. On the web, the first write makes the encryption
/// key: two at once make two and keep one, which loses what the other encrypted.
/// See https://github.com/juliansteenbakker/flutter_secure_storage/issues/1289
class SequentialSecureStorage extends FlutterSecureStorage {
  const SequentialSecureStorage({super.aOptions});

  static Future<void>? _lastWrite;

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) {
    Future<void> write() => super.write(
      key: key,
      value: value,
      iOptions: iOptions,
      aOptions: aOptions,
      lOptions: lOptions,
      webOptions: webOptions,
      mOptions: mOptions,
      wOptions: wOptions,
    );

    final written = _lastWrite?.then((_) => write()) ?? write();
    late final Future<void> settled;
    settled = written.then((_) {}, onError: (_) {}).whenComplete(() {
      if (identical(_lastWrite, settled)) _lastWrite = null;
    });
    _lastWrite = settled;
    return written;
  }
}

/// Whether [error] means that no Linux keyring answers. The plugin has no code
/// for it, but starts the message with the libsecret function that failed.
bool isKeyringMissing(Object error) =>
    error is PlatformException &&
    (error.message?.startsWith('secret_service_get_sync') ?? false);
