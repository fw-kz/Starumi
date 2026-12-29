
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/platform/app_window.dart';
import 'package:kazumi/services/system_service.dart';
import 'package:kazumi/utils/platform.dart';

class DisplayModeService {
  DisplayModeService._();

  static Future<void> _pendingFullscreen = Future.value();
  static Future<void>? _pendingSystemBars;
  static Object? _systemBarsOwner;
  static bool _systemBarsHidden = false;

  /// The app was upright and has been turned for a video.
  static bool _turned = false;

  /// The way back upright, as long as the app doesn't follow the phone again.
  static Object? _wayBack;

  /// Longer than iOS takes to turn the app.
  static const _turnTime = Duration(seconds: 1);

  static Future<void> applyVideoFullscreen(bool fullscreen) {
    return _pendingFullscreen = _pendingFullscreen.then((_) async {
      if (isDesktop) {
        await _attempt(() => AppWindow.instance.setFullscreen(fullscreen));
        return;
      }
      if (fullscreen) {
        // Still on its way back upright counts as upright.
        _turned = _isUpright || _wayBack != null;
        _wayBack = null;
        await _orient(const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      } else if (_turned) {
        // iOS keeps to a turn an app has asked for until the phone itself is
        // turned. A phone that was upright all along would show everything
        // sideways, so the app asks for the way back as well.
        _turned = false;
        await _orient(const [DeviceOrientation.portraitUp]);
        unawaited(_followPhone(_wayBack = Object()));
      } else if (_wayBack == null) {
        await _orient(const []);
      }
    });
  }

  /// Lets the app turn with the phone again. One that is still held sideways
  /// would take it straight back, so that waits until the phone is upright too.
  static Future<void> _followPhone(Object wayBack) async {
    await Future<void>.delayed(_turnTime);
    if (!identical(_wayBack, wayBack)) return;
    await _attempt(SystemService.heldUpright);
    if (!identical(_wayBack, wayBack)) return;
    _wayBack = null;
    await _orient(const []);
  }

  static bool get _isUpright {
    final view = WidgetsBinding.instance.platformDispatcher.implicitView;
    return view == null || view.physicalSize.height >= view.physicalSize.width;
  }

  static Future<void> _orient(List<DeviceOrientation> allowed) =>
      _attempt(() => SystemChrome.setPreferredOrientations(allowed));

  /// Outgoing pages cannot release chrome owned by the next visible page.
  static Future<void> setSystemBarsHidden({
    required Object owner,
    required bool hidden,
  }) {
    _systemBarsOwner = owner;
    return _setSystemBarsHidden(hidden);
  }

  static Future<void> releaseSystemBars(Object owner) {
    if (!identical(_systemBarsOwner, owner)) {
      return _pendingSystemBars ?? Future.value();
    }
    _systemBarsOwner = null;
    return _setSystemBarsHidden(false);
  }

  static Future<void> _setSystemBarsHidden(bool hidden) {
    if (_systemBarsHidden == hidden) {
      return _pendingSystemBars ?? Future.value();
    }
    _systemBarsHidden = hidden;
    // Rotation acknowledgements must not delay immersion or route cleanup.
    late final Future<void> request;
    request = (_pendingSystemBars ?? Future<void>.value())
        .then((_) => _attempt(() async {
              await SystemChrome.setEnabledSystemUIMode(
                hidden ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
              );
            }))
        .whenComplete(() {
      if (identical(_pendingSystemBars, request)) _pendingSystemBars = null;
    });
    return _pendingSystemBars = request;
  }

  static Future<void> _attempt(Future<void> Function() operation) async {
    try {
      await operation();
    } catch (error, stackTrace) {
      KazumiLogger().e('Display: failed to apply video display mode',
          error: error, stackTrace: stackTrace);
    }
  }
}
