import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kazumi/services/system_service.dart';

class ThemeProvider extends ChangeNotifier {
  ThemeMode themeMode = ThemeMode.system;
  late ThemeData light;
  late ThemeData dark;

  void setTheme(ThemeData light, ThemeData dark, {bool notify = true}) {
    this.light = light;
    this.dark = dark;
    if (notify) notifyListeners();
  }

  void setThemeMode(ThemeMode mode, {bool notify = true}) {
    themeMode = mode;
    unawaited(SystemService.setAppearance(mode));
    if (notify) notifyListeners();
  }
}
