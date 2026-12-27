
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kazumi/services/logging/logger.dart';

class DisplayModeService {
  DisplayModeService._();

  static Future<void> _pendingFullscreen = Future.value();
  static Future<void>? _pendingSystemBars;
  static Object? _systemBarsOwner;
  static bool _systemBarsHidden = false;

  /// The app was upright and has been turned for a video.
  static bool _turned = false;

  /// Lets the app follow the phone again once it is back upright.
  static Timer? _release;

  /// Longer than iOS takes to turn the app.
  static const _turnTime = Duration(seconds: 1);

  static Future<void> applyVideoFullscreen(bool fullscreen) {
    return _pendingFullscreen = _pendingFullscreen.then((_) async {
      if (fullscreen) {
        // Still on its way back upright counts as upright.
        _turned = _isUpright || (_release?.isActive ?? false);
        _release?.cancel();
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
        _release = Timer(_turnTime, () => unawaited(_orient(const [])));
      } else if (!(_release?.isActive ?? false)) {
        await _orient(const []);
      }
    });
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
