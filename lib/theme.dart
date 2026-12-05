import 'package:material_ui/material_ui.dart';

const menuShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(12)),
);

ThemeData appTheme(Brightness brightness) =>
    ThemeData.from(
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.teal,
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
