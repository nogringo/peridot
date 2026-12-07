import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth_darwin/types/auth_messages_macos.dart';
import 'package:local_auth_platform_interface/local_auth_platform_interface.dart';
import 'package:peridot/utils/system_localizations.dart';

enum DeviceAuthResult {
  confirmed,

  /// The user gave up, or is someone else.
  refused,

  /// The device has nothing to recognize its user with.
  notSetUp,
}

/// Asks the user to prove who they are the way they unlock the device: with a
/// fingerprint, their face, a PIN or a password.
abstract final class DeviceAuth {
  // local_auth needs a FragmentActivity on Android, which SharedEngineActivity is not.
  static const _androidChannel = MethodChannel('peridot/auth');

  static bool get isSupported =>
      !kIsWeb &&
      [
        TargetPlatform.android,
        TargetPlatform.macOS,
        TargetPlatform.windows,
      ].contains(defaultTargetPlatform);

  static Future<DeviceAuthResult> confirm() async {
    try {
      return defaultTargetPlatform == TargetPlatform.android
          ? await _confirmOnAndroid()
          : await _confirmOnDesktop();
    } on PlatformException {
      return DeviceAuthResult.refused;
    } on MissingPluginException {
      // no activity to ask from
      return DeviceAuthResult.refused;
    }
  }

  static Future<DeviceAuthResult> _confirmOnAndroid() async {
    final result = await _androidChannel.invokeMethod<String>(
      'confirm',
      _capitalize(systemLocalizations().confirmIdentity),
    );
    return DeviceAuthResult.values.byName(result!);
  }

  static Future<DeviceAuthResult> _confirmOnDesktop() async {
    final l10n = systemLocalizations();
    final isMacOS = defaultTargetPlatform == TargetPlatform.macOS;
    try {
      final isConfirmed = await LocalAuthPlatform.instance.authenticate(
        // macOS writes it after "Peridot is trying to"
        localizedReason: isMacOS
            ? l10n.confirmIdentity
            : _capitalize(l10n.confirmIdentity),
        authMessages: [
          if (isMacOS) MacOSAuthMessages(cancelButton: l10n.cancel),
        ],
      );
      return isConfirmed
          ? DeviceAuthResult.confirmed
          : DeviceAuthResult.refused;
    } on LocalAuthException catch (e) {
      return switch (e.code) {
        // the last two: Windows without Windows Hello
        LocalAuthExceptionCode.noCredentialsSet ||
        LocalAuthExceptionCode.noBiometricsEnrolled ||
        LocalAuthExceptionCode.noBiometricHardware => DeviceAuthResult.notSetUp,
        _ => DeviceAuthResult.refused,
      };
    }
  }

  static String _capitalize(String text) =>
      text[0].toUpperCase() + text.substring(1);
}
