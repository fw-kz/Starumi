import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:kazumi/bean/dialog/app_alert.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/platform/app_window.dart';
import 'package:kazumi/services/player/own_looks.dart';

/// Looks that someone opens outside the app: in Files, in a chat, or with a
/// double click.
abstract final class OpenedLooks {
  static const _phone = MethodChannel('starumi/system');
  static bool _isStarted = false;

  /// Call when a dialog can be shown.
  static void start() {
    if (_isStarted) return;
    _isStarted = true;
    if (Platform.isIOS) {
      _phone.setMethodCallHandler((call) async {
        if (call.method == 'lookOpened') await _look();
      });
    } else if (Platform.isWindows) {
      AppWindow.instance.onFileOpened = () => unawaited(_look());
    } else {
      return;
    }
    unawaited(_look());
  }

  static Future<void> _look() async {
    try {
      final found = Platform.isIOS
          ? switch (await _phone.invokeMethod<String>('takeLook')) {
              final text? => OwnLooks.read(text),
              null => null,
            }
          : switch (await AppWindow.instance.takeFile()) {
              final path? => await OwnLooks.readFile(File(path)),
              null => null,
            };
      if (found == null) return;
      final sure = await askFirst(
        null,
        title: 'Add ${found.name}?',
        message: 'You find it in the player, under Colour, after the other looks.',
        action: 'Add',
      );
      if (!sure) return;
      final look = await OwnLooks.instance.add(found);
      KazumiDialog.showToast(message: '${look.name} is one of your looks now');
    } on FormatException {
      KazumiDialog.showToast(message: 'This file isn\'t a Starumi look');
    } catch (e) {
      KazumiLogger().w('OpenedLooks: failed to read one', error: e);
      KazumiDialog.showToast(message: 'Couldn\'t read the look');
    }
  }
}
