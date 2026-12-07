import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:peridot/controllers/controller.dart';
import 'package:peridot/services/android_signer.dart';
import 'package:peridot/services/device_auth.dart';
import 'package:peridot/services/request_window.dart';
import 'package:peridot/storage/secure_storage.dart';

/// How long Peridot stays unlocked without a touch, a click or a key.
enum LockDelay {
  /// Locks as soon as the user leaves, too.
  leaving(Duration(minutes: 1)),
  oneMinute(Duration(minutes: 1)),
  fiveMinutes(Duration(minutes: 5)),
  oneHour(Duration(hours: 1));

  final Duration duration;

  const LockDelay(this.duration);
}

/// Hides Peridot until the user proves who they are, see [DeviceAuth]. The
/// bunker does not stop: the rules still answer the apps.
class AppLock extends Controller {
  /// Null where Peridot cannot lock.
  static AppLock? to;

  static const _enabledKey = 'app_lock';
  static const _delayKey = 'app_lock_delay';

  final AndroidSigner? androidSigner;
  final DateTime Function() _now;

  bool isEnabled = false;
  LockDelay delay = LockDelay.oneMinute;
  bool isLocked = false;

  /// The last try to unlock found nothing to recognize the user with.
  bool isNotSetUp = false;

  /// The user left since they were last asked: their return asks again. Not
  /// each resume, as one follows the dialog of the system they just closed.
  bool _hasLeft = true;

  /// The dialog of the system is over Peridot, which is not leaving it.
  bool _isConfirming = false;

  late DateTime _lastUse = _now();
  Timer? _idleTimer;
  Timer? _leftTimer;
  late final AppLifecycleListener _lifecycle;

  AppLock({this.androidSigner, this._now = DateTime.now});

  Future<AppLock> init() async {
    isEnabled = await secureStorage.read(key: _enabledKey) == 'true';
    final savedDelay = await secureStorage.read(key: _delayKey);
    delay = LockDelay.values.asNameMap()[savedDelay] ?? delay;
    isLocked = isEnabled;

    _lifecycle = AppLifecycleListener(onStateChange: _onStateChange);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    HardwareKeyboard.instance.addHandler(_onKey);
    androidSigner?.addListener(_onAndroidCalls);
    return this;
  }

  /// An Android app opened Peridot, whose rules may answer it without the user.
  bool get isWaitingForCall =>
      androidSigner != null &&
      androidSigner!.isOpen &&
      androidSigner!.current == null;

  /// Returns anything but [DeviceAuthResult.confirmed] when nothing changed.
  Future<DeviceAuthResult> setEnabled(bool enabled) =>
      _change(_enabledKey, '$enabled', () => isEnabled = enabled);

  /// See [setEnabled].
  Future<DeviceAuthResult> setDelay(LockDelay delay) =>
      _change(_delayKey, delay.name, () => this.delay = delay);

  Future<DeviceAuthResult> _change(
    String key,
    String value,
    VoidCallback apply,
  ) async {
    final result = await _confirm();
    if (result != DeviceAuthResult.confirmed) return result;
    await secureStorage.write(key: key, value: value);
    apply();
    _restartIdleTimer();
    update();
    return result;
  }

  /// Whether the user may see a key: always without the lock, otherwise once
  /// they prove who they are, even when Peridot is unlocked.
  Future<bool> confirmUser() async =>
      !isEnabled || await _confirm() == DeviceAuthResult.confirmed;

  void lock() {
    if (!isEnabled || isLocked) return;
    isLocked = true;
    _idleTimer?.cancel();
    update();
  }

  Future<void> unlock() async {
    if (!isLocked || _isConfirming) return;
    _hasLeft = false;
    final result = await _confirm();
    isNotSetUp = result == DeviceAuthResult.notSetUp;
    if (result == DeviceAuthResult.confirmed) {
      isLocked = false;
      _restartIdleTimer();
      // A finger still on the sensor must not answer the request it uncovers.
      RequestWindow.lockAnswers();
    }
    update();
  }

  /// Asks for the user once they are back, unless there is nothing to show.
  void askOnReturn() {
    if (!isLocked || !_hasLeft || isWaitingForCall) return;
    if (_state != AppLifecycleState.resumed) return;
    unawaited(unlock());
  }

  Future<DeviceAuthResult> _confirm() async {
    if (_isConfirming) return DeviceAuthResult.refused;
    _isConfirming = true;
    _leftTimer?.cancel();
    try {
      return await DeviceAuth.confirm();
    } finally {
      _isConfirming = false;
      // The user may have left from the dialog. Peridot takes a moment to come back if not.
      _leftTimer = Timer(const Duration(seconds: 1), () {
        if (_isAway(_state)) _onLeave();
      });
    }
  }

  static AppLifecycleState? get _state =>
      WidgetsBinding.instance.lifecycleState;

  /// On Android, the notification shade makes Peridot inactive. On a
  /// computer, so does another window in front of it.
  static bool _isAway(AppLifecycleState? state) => switch (state) {
    AppLifecycleState.resumed => false,
    AppLifecycleState.inactive => !AndroidSigner.isSupported,
    _ => true,
  };

  void _onStateChange(AppLifecycleState state) {
    if (_isConfirming) return;
    if (_isAway(state)) _onLeave();
    if (state != AppLifecycleState.resumed) return;
    _lockIfIdle();
    askOnReturn();
  }

  void _onLeave() {
    _hasLeft = true;
    if (delay == LockDelay.leaving) lock();
  }

  void _onAndroidCalls() {
    if (!isLocked) return;
    update();
    askOnReturn();
  }

  void _onPointer(PointerEvent event) => _onUse();

  bool _onKey(KeyEvent event) {
    _onUse();
    return false;
  }

  void _onUse() {
    if (!isEnabled || isLocked) return;
    _lockIfIdle();
    if (!isLocked) _restartIdleTimer();
  }

  /// For the time the device slept, which the timer does not count.
  void _lockIfIdle() {
    final idle = _now().difference(_lastUse);
    if (idle.isNegative || idle >= delay.duration) lock();
  }

  void _restartIdleTimer() {
    _idleTimer?.cancel();
    if (!isEnabled || isLocked) return;
    _lastUse = _now();
    _idleTimer = Timer(delay.duration, lock);
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _leftTimer?.cancel();
    _lifecycle.dispose();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    HardwareKeyboard.instance.removeHandler(_onKey);
    androidSigner?.removeListener(_onAndroidCalls);
    super.dispose();
  }
}
