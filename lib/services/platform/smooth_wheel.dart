import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Lets pages glide when the wheel of a mouse is turned.
///
/// A wheel turns in notches, and Flutter moves a page by all of a notch at
/// once. Here each is handed on in small parts, one a frame. That is done
/// before anything on the page hears of it, so all lists scroll the same way.
/// Touchpads scroll in small steps already, and are left alone.
class SmoothWheelBinding extends WidgetsFlutterBinding {
  static void ensureInitialized() {
    _instance ??= SmoothWheelBinding();
  }

  static SmoothWheelBinding? _instance;

  final _glide = WheelGlide();
  Ticker? _ticker;
  Duration _last = Duration.zero;
  PointerScrollEvent? _event;

  /// Less than this comes from a wheel without notches.
  static const _notch = 24.0;

  @override
  void handlePointerEvent(PointerEvent event) {
    if (event is PointerScrollEvent &&
        event.kind == PointerDeviceKind.mouse &&
        (_glide.isMoving || event.scrollDelta.distance >= _notch) &&
        !platformDispatcher.accessibilityFeatures.disableAnimations) {
      _event = event;
      _glide.add(event.scrollDelta);
      final ticker = _ticker ??= Ticker(_onFrame);
      if (!ticker.isActive) {
        _last = Duration.zero;
        ticker.start();
      }
      return;
    }
    // Nothing should move under a pressed button.
    if (event is PointerDownEvent) _stop();
    super.handlePointerEvent(event);
  }

  void _stop() {
    _glide.stop();
    _ticker?.stop();
  }

  void _onFrame(Duration elapsed) {
    final passed = elapsed - _last;
    _last = elapsed;
    final step = _glide.advance(math.min(
        0.05,
        passed == Duration.zero
            ? 1 / 120
            : passed.inMicroseconds / Duration.microsecondsPerSecond));
    final event = _event!;
    if (step != Offset.zero) {
      super.handlePointerEvent(PointerScrollEvent(
        viewId: event.viewId,
        timeStamp: event.timeStamp,
        kind: event.kind,
        device: event.device,
        position: event.position,
        scrollDelta: step,
        embedderId: event.embedderId,
      ));
    }
    if (!_glide.isMoving) _ticker!.stop();
  }
}

/// How far to scroll in each frame: quickly up to speed, and softly to a stop
/// where the notches lead.
class WheelGlide {
  var _left = Offset.zero;
  var _speed = Offset.zero;

  /// How tightly the page follows the wheel.
  static const _pull = 17.0;

  bool get isMoving => _left != Offset.zero || _speed != Offset.zero;

  void add(Offset delta) {
    // Turned the other way, it doesn't finish the first way.
    _left = Offset(
      _left.dx * delta.dx < 0 ? delta.dx : _left.dx + delta.dx,
      _left.dy * delta.dy < 0 ? delta.dy : _left.dy + delta.dy,
    );
  }

  void stop() => _left = _speed = Offset.zero;

  /// The way to go in the next [seconds]. All steps add up to what was added.
  Offset advance(double seconds) {
    // A spring that is just stiff enough not to swing.
    final fade = math.exp(-_pull * seconds);
    final rush = _speed - _left * _pull;
    final left = (_left - rush * seconds) * fade;
    final speed = (_speed - rush * _pull * seconds) * fade;
    if (left.distance < 0.4 && speed.distance < 12) {
      final rest = _left;
      stop();
      return rest;
    }
    final step = _left - left;
    _left = left;
    _speed = speed;
    return step;
  }
}
