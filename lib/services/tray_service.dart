import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart'
    show WidgetsBinding, basicLocaleListResolution;
import 'package:nativeapi/nativeapi.dart' show Application;
import 'package:peridot/config.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:tray_manager/tray_manager.dart' as tray;
import 'package:window_manager/window_manager.dart'
    show Window, WindowCloseRequestedEvent, WindowEvent, WindowManager;

/// Where the window was before [TrayService.raiseWindow] brought it forward.
enum WindowPlace { behind, minimized, hidden }

class TrayService {
  static late final TrayService to;

  static bool get isSupported =>
      !kIsWeb &&
      [
        TargetPlatform.macOS,
        TargetPlatform.windows,
        TargetPlatform.linux,
      ].contains(defaultTargetPlatform);

  static bool get _isMacOS => defaultTargetPlatform == TargetPlatform.macOS;
  static bool get _isLinux => defaultTargetPlatform == TargetPlatform.linux;

  // nativeapi only knows the app to give the focus back to after show() or focus().
  static const _macOSFocus = MethodChannel('peridot/focus');

  final _storage = const FlutterSecureStorage();
  final closeToTray = ValueNotifier(true);

  Window? _window;
  tray.TrayIcon? _trayIcon;

  Future<TrayService> init() async {
    if (!isSupported) return this;

    closeToTray.value = await _storage.read(key: 'close_to_tray') != 'false';

    _window = WindowManager.instance.getCurrent();
    _window?.addListener(_onWindowEvent);
    _trayIcon = _createTrayIcon();

    return this;
  }

  Future<void> setCloseToTray(bool enabled) async {
    closeToTray.value = enabled;
    await _storage.write(key: 'close_to_tray', value: '$enabled');
  }

  void showWindow() {
    _window?.show();
    _window?.focus();
  }

  /// Brings the window in front of the others without taking the keyboard
  /// from the app in front. Tells where it was, null when it stays where it
  /// is: in front already, or minimized on Linux.
  WindowPlace? raiseWindow() {
    final window = _window;
    if (window == null || window.isFocused) return null;
    final WindowPlace place;
    if (window.isMinimized) {
      // showInactive() does not restore a minimized window on Linux.
      if (_isLinux) return null;
      place = WindowPlace.minimized;
    } else if (!window.isVisible) {
      place = WindowPlace.hidden;
    } else {
      place = WindowPlace.behind;
    }

    if (_isMacOS) {
      unawaited(_macOSFocus.invokeMethod('remember'));
      window.showInactive();
      return place;
    }
    if (place != WindowPlace.behind) window.showInactive();
    // Showing does not raise a visible window on Windows and Linux, a round trip through topmost does.
    if (!window.isAlwaysOnTop) {
      window
        ..isAlwaysOnTop = true
        ..isAlwaysOnTop = false;
    }
    return place;
  }

  /// Gives the keyboard back to the app in front when [raiseWindow] brought
  /// the window forward, which comes back over it, and puts the window back
  /// to the [place] it was.
  Future<void> lowerWindow(WindowPlace place) async {
    if (_isMacOS) {
      await _macOSFocus.invokeMethod('restore');
    } else {
      _window?.blur();
    }
    switch (place) {
      case WindowPlace.behind:
        break;
      case WindowPlace.minimized:
        _window?.minimize();
      case WindowPlace.hidden:
        _window?.hide();
    }
  }

  void quit() {
    _trayIcon?.dispose();
    _trayIcon = null;
    Application.instance.quit(0);
  }

  void _onWindowEvent(WindowEvent event) {
    if (event is! WindowCloseRequestedEvent) return;

    event.request.cancel();
    if (closeToTray.value && _trayIcon != null) {
      _window?.hide();
    } else {
      quit();
    }
  }

  tray.TrayIcon? _createTrayIcon() {
    final trayIcon = tray.TrayIcon.create();
    if (trayIcon == null) return null;

    trayIcon.icon = tray.ImageAsset.fromAsset(
      _isMacOS
          ? 'assets/tray/tray_icon_template.png'
          : 'assets/tray/tray_icon.png',
    );
    trayIcon.isIconTemplate = _isMacOS;
    trayIcon.setTooltip(appTitle);

    final l10n = lookupAppLocalizations(
      basicLocaleListResolution(
        WidgetsBinding.instance.platformDispatcher.locales,
        AppLocalizations.supportedLocales,
      ),
    );
    final menu = tray.Menu.create();
    if (menu != null) {
      menu.addItem(_menuItem(l10n.trayShow, showWindow));
      menu.addSeparator();
      menu.addItem(_menuItem(l10n.trayQuit, quit));
      trayIcon.setContextMenu(menu);
      // On Windows a click shows the window instead. Linux panels need a
      // trigger set but decide themselves when the menu opens.
      trayIcon.setContextMenuTrigger(
        _isMacOS
            ? tray.ContextMenuTrigger.clicked
            : tray.ContextMenuTrigger.rightClicked,
      );
    }

    if (!_isMacOS) {
      trayIcon.addListener((event) {
        if (event is tray.TrayIconClickedEvent) showWindow();
      });
    }

    trayIcon.setVisible(true);
    return trayIcon;
  }

  tray.MenuItem? _menuItem(String label, VoidCallback onClicked) {
    final item = tray.MenuItem.createWithLabelAndType(
      label,
      tray.MenuItemType.normal,
    );
    item?.addListener((event) {
      if (event is tray.MenuItemClickedEvent) onClicked();
    });
    return item;
  }
}
