import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// By default, the plugin erases what Android fails to read: here, the keys of
/// the user.
const secureStorage = FlutterSecureStorage(
  aOptions: AndroidOptions(resetOnError: false),
);
