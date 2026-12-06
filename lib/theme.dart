import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

// Without it, Android puts a light scrim behind the three-button navigation
// bar, which stays light while a dialog darkens the page.
SystemUiOverlayStyle navigationBarStyle(Brightness brightness) =>
    SystemUiOverlayStyle(
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
      systemNavigationBarIconBrightness: brightness == Brightness.light
          ? Brightness.dark
          : Brightness.light,
    );

const menuShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(12)),
);

ThemeData appTheme(Brightness brightness) =>
    ThemeData.from(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFFB4C424),
        brightness: brightness,
      ),
    ).copyWith(
      menuTheme: MenuThemeData(
        style: MenuStyle(shape: WidgetStatePropertyAll(menuShape)),
      ),
      popupMenuTheme: PopupMenuThemeData(shape: menuShape),
      // Material 3 caps dialogs at 560dp; Flutter only sets a minimum.
      dialogTheme: DialogThemeData(
        constraints: BoxConstraints(minWidth: 280, maxWidth: 560),
      ),
    );
