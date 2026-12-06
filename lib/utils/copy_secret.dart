import 'package:flutter/services.dart';
import 'package:peridot/services/android_signer.dart';

Future<void> copySecret(String secret) => AndroidSigner.isSupported
    ? AndroidSigner.copySecret(secret)
    : Clipboard.setData(ClipboardData(text: secret));
