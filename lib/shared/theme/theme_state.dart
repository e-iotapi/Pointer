import 'package:cgpa_calculator/shared/theme/circle_reveal.dart';
import 'package:flutter/foundation.dart';
import 'package:cgpa_calculator/shared/theme/palette.dart';
import 'package:cgpa_calculator/core/settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The system bars follow the palette (docs/topics/05_ui_and_routing.md): the nav bar takes the
/// page background, and its icons and the status bar's contrast with it.
void setnavcolor() {
  final dark = thm.isDark;
  SystemChrome.setSystemUIOverlayStyle(
    (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
      systemNavigationBarColor: thm.background,
      systemNavigationBarIconBrightness:
          dark ? Brightness.light : Brightness.dark,
    ),
  );
}

/// The palette of the saved theme.
var thm = AppPalette.byName(AppSettings.instance.theme);

/// Switches light or dark under the circle reveal and saves it. [then]
/// runs with the change, while the old screen still covers it.
Future<void> switchTheme(bool dark, {VoidCallback? then}) async {
  final name = dark ? 'Black' : 'White';
  if (name == AppSettings.instance.theme) return;
  await ThemeReveal.run(() {
    AppSettings.instance.theme = name;
    thm = AppPalette.byName(AppSettings.instance.theme);
    themeVersion.value++;
    then?.call();
  }, from: thm.background);
  setnavcolor();
  await AppSettings.instance.saveTheme();
}

/// Bumped when [thm] changes, so the app rebuilds with the new theme.
final themeVersion = ValueNotifier(0);
