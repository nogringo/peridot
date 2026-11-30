import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart'
    show WidgetsBinding, basicLocaleListResolution;
import 'package:nativeapi/nativeapi.dart' show Application;
import 'package:peridot/config.dart';
import 'package:peridot/l10n/app_localizations.dart';
import 'package:tray_manager/tray_manager.dart' as tray;
import 'package:window_manager/window_manager.dart'
    show Window, WindowCloseRequestedEvent, WindowEvent, WindowManager;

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
