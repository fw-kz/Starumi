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

  /// Only the video, in a small window that stays on top of the other apps.
  final small = ValueNotifier(false);
  static const _smallWidth = 480.0;
  static const _smallMargin = 20.0;
  Rect? _beforeSmall;
  bool _wasMaximised = false;
  Future<void> _changing = Future.value();

  /// Waits as an icon beside the clock.
  final hidden = ValueNotifier(false);
  Timer? _remembering;

  /// What Windows has no plugin for, see windows/runner/desktop_shell.cpp.
  static const _shell = MethodChannel('starumi/desktop');

  /// Before the first frame, so that the window opens as it was left.
  static Future<void> prepare() async {
    if (!isDesktop) return;
    await instance._prepare();
    await _loadFonts();
  }

  Future<void> _prepare() async {
    try {
      await windowManager.ensureInitialized();
      final startMaximised = GStorage.getSetting(SettingsKeys.windowMaximised);
      if (Platform.isWindows) {
        _shell.setMethodCallHandler(_onShell);
        hidden.value = await _shell.invokeMethod<bool>(
                'waits', {'maximised': startMaximised}) ??
            false;
        await _applyCloseToTray();
      }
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
      // Someone opens it from there, and it gets its size then.
      if (hidden.value) return;
      if (startMaximised) {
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

  Future<void> _onShell(MethodCall call) async {
    switch (call.method) {
      case 'hidden':
        hidden.value = true;
      case 'shown':
        hidden.value = false;
      case 'fileOpened':
        onFileOpened?.call();
    }
  }

  /// Someone has opened a file with the app, for which [takeFile] asks.
  VoidCallback? onFileOpened;

  /// The path of that file, once.
  Future<String?> takeFile() => _shell.invokeMethod<String>('takeFile');

  Future<void> setFullscreen(bool value) async {
    if (fullscreen.value == value) return;
    fullscreen.value = value;
    if (!Platform.isWindows) return windowManager.setFullScreen(value);
    // The one of window_manager leaves the title bar of Windows on top of a
    // window that was maximised.
    await _shell.invokeMethod<void>('setFullscreen', {'on': value});
    if (!value) maximised.value = await windowManager.isMaximized();
  }

  /// Shrinks the window to a video of that [shape] in a corner of the screen, or
  /// makes it what it was before.
  Future<void> setSmall(bool value, {double shape = 16 / 9}) =>
      _changing = _changing.then((_) async {
        if (small.value == value) return;
        try {
          if (value) {
            await setFullscreen(false);
            _wasMaximised = await windowManager.isMaximized();
            small.value = true;
            if (_wasMaximised) await windowManager.unmaximize();
            _beforeSmall = await windowManager.getBounds();
            final screen = await _screenAt(_beforeSmall!.center);
            final height = _smallWidth / shape;
            await windowManager.setMinimumSize(Size(240, 240 / shape));
            await windowManager.setBounds(Rect.fromLTWH(
              screen.right - _smallWidth - _smallMargin,
              screen.bottom - height - _smallMargin,
              _smallWidth,
              height,
            ));
            await windowManager.setAspectRatio(shape);
            await windowManager.setAlwaysOnTop(true);
          } else {
            await windowManager.setAlwaysOnTop(false);
            // No shape of its own again.
            await windowManager.setAspectRatio(0);
            await windowManager.setMinimumSize(_smallest);
            if (_beforeSmall case final before?) {
              await windowManager.setBounds(before);
            }
            if (_wasMaximised) await windowManager.maximize();
            small.value = false;
            maximised.value = _wasMaximised;
          }
        } catch (e) {
          KazumiLogger().w('AppWindow: no small window', error: e);
        }
      });

  /// The part of the screen under [point] that the taskbar leaves free.
  static Future<Rect> _screenAt(Offset point) async {
    Rect areaOf(Display display) =>
        (display.visiblePosition ?? Offset.zero) &
        (display.visibleSize ?? display.size);
    for (final display in await screenRetriever.getAllDisplays()) {
      final area = areaOf(display);
      if (area.contains(point)) return area;
    }
    return areaOf(await screenRetriever.getPrimaryDisplay());
  }

  /// Done at once, unless the app waits beside the clock.
  Future<void> whenShown() {
    if (!hidden.value) return Future.value();
    final shown = Completer<void>();
    void look() {
      if (hidden.value || shown.isCompleted) return;
      hidden.removeListener(look);
      shown.complete();
    }

    hidden.addListener(look);
    return shown.future;
  }

  Future<void> _applyCloseToTray() => _shell.invokeMethod<void>(
      'setCloseToTray', {'on': GStorage.getSetting(SettingsKeys.closeToTray)});

  /// Whether closing the window leaves the app running beside the clock.
  Future<void> setCloseToTray(bool value) async {
    await GStorage.putSetting(SettingsKeys.closeToTray, value);
    await _applyCloseToTray();
  }

  /// Whether the app opens with Windows, and then waits beside the clock. Only
  /// Windows knows, as people can also change it there.
  Future<({bool on, bool inBackground})> openedAtLaunch() async {
    final answer =
        await _shell.invokeMapMethod<String, bool>('openedAtLaunch');
    return (
      on: answer?['on'] ?? false,
      inBackground: answer?['inBackground'] ?? false,
    );
  }

  /// False when Windows doesn't allow it.
  Future<bool> setOpenedAtLaunch(bool on, {required bool inBackground}) async =>
      await _shell.invokeMethod<bool>(
          'setOpenedAtLaunch', {'on': on, 'inBackground': inBackground}) ??
      false;

  /// Ends the app, even when closing it would only hide it.
  Future<void> quit() => _shell.invokeMethod<void>('quit');

  Future<void> minimise() => windowManager.minimize();

  Future<void> toggleMaximised() =>
      maximised.value ? windowManager.unmaximize() : windowManager.maximize();

  Future<void> close() => windowManager.close();

  @override
  void onWindowMaximize() => _maximised(true);

  @override
  void onWindowUnmaximize() => _maximised(false);

  void _maximised(bool value) {
    // A window that fills the screen is neither, and goes back to what it was.
    if (fullscreen.value || small.value) return;
    maximised.value = value;
    unawaited(GStorage.putSetting(SettingsKeys.windowMaximised, value));
  }

  // The desktop can also do these by itself, though Windows doesn't.
  @override
  void onWindowEnterFullScreen() {
    if (!Platform.isWindows) fullscreen.value = true;
  }

  @override
  void onWindowLeaveFullScreen() {
    if (!Platform.isWindows) fullscreen.value = false;
  }

  @override
  void onWindowResize() {
    _remembering?.cancel();
    _remembering = Timer(const Duration(milliseconds: 600), () async {
      if (fullscreen.value ||
          small.value ||
          await windowManager.isMaximized()) {
        return;
      }
      final size = await windowManager.getSize();
      await GStorage.putSetting(
        SettingsKeys.windowSize,
        '${size.width.round()}x${size.height.round()}',
      );
    });
  }
}
