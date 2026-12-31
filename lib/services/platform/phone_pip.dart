import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/services/logging/logger.dart';

/// Picture in picture on an iPhone, where iOS draws the small window itself.
/// See PictureInPicture.swift in packages/media_kit_video.
class PhonePip {
  PhonePip._();

  static final instance = PhonePip._();

  static const _channel = MethodChannel('starumi/pip');

  /// Whether the small window is open.
  final isActive = ValueNotifier(false);

  /// Whether this phone can do it. It is known soon after the start.
  final isSupported = ValueNotifier(false);

  /// What someone does in the small window.
  ValueChanged<bool>? onPlay;
  Future<void> Function(Duration by)? onSkip;
  VoidCallback? onClosed;

  /// The small window opens by itself when someone leaves the app.
  bool _starts = false;
  bool _isAttached = false;
  bool _isPlaying = false;

  bool get opensOnLeaving => _isAttached && _starts && _isPlaying;

  Future<void> prepare() async {
    if (!Platform.isIOS) return;
    _channel.setMethodCallHandler(_handle);
    isSupported.value = await _ask<bool>('isSupported') ?? false;
  }

  Future<void> _handle(MethodCall call) async {
    switch (call.method) {
      case 'active':
        isActive.value = call.arguments as bool;
      case 'play':
        onPlay?.call(call.arguments as bool);
      case 'skip':
        await onSkip?.call(
          Duration(milliseconds: ((call.arguments as num) * 1000).round()),
        );
      case 'closed':
        onClosed?.call();
    }
  }

  static Future<T?> _ask<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } catch (e) {
      KazumiLogger().w('PhonePip: $method failed', error: e);
      return null;
    }
  }

  /// Shows the video of the player with this [handle] from now on.
  Future<void> attach(int handle, {required bool starts}) async {
    if (!isSupported.value) return;
    _starts = starts;
    _isAttached =
        await _ask<bool>('attach', {'handle': handle, 'auto': starts}) ?? false;
  }

  /// Tells how the video stands. From there on iOS counts by itself.
  Future<void> update({
    required bool playing,
    required Duration position,
    required Duration duration,
    required double speed,
  }) async {
    _isPlaying = playing;
    if (!_isAttached) return;
    await _ask<void>('update', {
      'playing': playing,
      'position': position.inMilliseconds / 1000,
      'duration': duration.inMilliseconds / 1000,
      'speed': speed,
    });
  }

  /// False when there is no picture to show yet.
  Future<bool> start() async => await _ask<bool>('start') ?? false;

  Future<void> stop() => _ask<void>('stop');

  Future<void> detach() async {
    if (!_isAttached) return;
    _isAttached = false;
    _isPlaying = false;
    isActive.value = false;
    await _ask<void>('detach');
  }
}
