import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/platform.dart';
import 'package:kazumi/utils/theme.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

/// The window of the app on a computer: its size, and whether it fills the
/// screen.
class AppWindow with WindowListener {
  AppWindow._();

  static final instance = AppWindow._();

  static const _smallest = Size(860, 600);
  static const _usual = Size(1360, 860);

  final fullscreen = ValueNotifier(false);
  final maximised = ValueNotifier(false);
  Timer? _remembering;

  /// Before the first frame, so that the window opens as it was left.
  static Future<void> prepare() async {
    if (!isDesktop) return;
    await instance._prepare();
    await _loadFonts();
  }

  Future<void> _prepare() async {
    try {
      await windowManager.ensureInitialized();
      final stored = GStorage.getSetting(SettingsKeys.windowSize).split('x');
      final width = double.tryParse(stored.first);
      final height = double.tryParse(stored.last);
      // It may have been left on a larger screen.
      final screen = await screenRetriever.getPrimaryDisplay();
      final room = screen.visibleSize ?? screen.size;
      double fit(double wanted, double least, double most) =>
          math.max(math.min(wanted, most), least);
      final size = Size(
        fit(width ?? _usual.width, _smallest.width, room.width),
        fit(height ?? _usual.height, _smallest.height, room.height),
      );
      await windowManager.waitUntilReadyToShow(
        WindowOptions(
          title: 'Starumi',
          size: size,
          minimumSize: _smallest,
          center: true,
          // The app draws its own, see DesktopFrame.
          titleBarStyle: TitleBarStyle.hidden,
          windowButtonVisibility: false,
        ),
      );
      windowManager.addListener(this);
      if (GStorage.getSetting(SettingsKeys.windowMaximised)) {
        await windowManager.maximize();
        maximised.value = true;
      }
      await windowManager.show();
      await windowManager.focus();
    } catch (e) {
      KazumiLogger().w('AppWindow: using the window as it is', error: e);
    }
  }

  /// Apple's fonts aren't on other computers. Inter is made for screens like
  /// they are, and comes with the app there, under the names of theirs.
  static Future<void> _loadFonts() async {
    final folder = File(Platform.resolvedExecutable).parent.path;
    Future<ByteData>? read(String name) {
      final file = File('$folder/data/fonts/$name');
      if (!file.existsSync()) return null;
      return file.readAsBytes().then(ByteData.sublistView);
    }

    try {
      for (final (family, name) in const [
        (AppleFont.text, 'Inter'),
        (AppleFont.display, 'InterDisplay'),
      ]) {
        final fonts = FontLoader(family);
        for (final weight in const [
          'Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold', 'Black', //
        ]) {
          if (read('$name-$weight.ttf') case final font?) fonts.addFont(font);
        }
        await fonts.load();
      }
    } catch (e) {
      KazumiLogger().w('AppWindow: using the fonts of the system', error: e);
    }
  }

  Future<void> setFullscreen(bool value) async {
    if (fullscreen.value == value) return;
    fullscreen.value = value;
    await windowManager.setFullScreen(value);
  }

  Future<void> minimise() => windowManager.minimize();

  Future<void> toggleMaximised() =>
      maximised.value ? windowManager.unmaximize() : windowManager.maximize();

  Future<void> close() => windowManager.close();

  @override
  void onWindowMaximize() => _maximised(true);

  @override
  void onWindowUnmaximize() => _maximised(false);

  void _maximised(bool value) {
    maximised.value = value;
    unawaited(GStorage.putSetting(SettingsKeys.windowMaximised, value));
  }

  // Windows can also do these by itself.
  @override
  void onWindowEnterFullScreen() => fullscreen.value = true;

  @override
  void onWindowLeaveFullScreen() => fullscreen.value = false;

  @override
  void onWindowResize() {
    _remembering?.cancel();
    _remembering = Timer(const Duration(milliseconds: 600), () async {
      if (fullscreen.value || await windowManager.isMaximized()) return;
      final size = await windowManager.getSize();
      await GStorage.putSetting(
        SettingsKeys.windowSize,
        '${size.width.round()}x${size.height.round()}',
      );
    });
  }
}
