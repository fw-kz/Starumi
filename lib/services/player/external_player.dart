import 'package:flutter/services.dart';
import 'package:kazumi/services/logging/logger.dart';

/// Hands a video to Apple's own player. See AppDelegate.swift.
class ExternalPlayer {
  ExternalPlayer._();

  static const _platform = MethodChannel('com.predidit.kazumi/intent');

  /// Opens a file by its path or a video by its address, at [position]. Returns
  /// false for one that Apple's player can't read, such as an MKV.
  static Future<bool> open(
    String address, {
    Map<String, String> headers = const {},
    Duration position = Duration.zero,
  }) async {
    try {
      return await _platform.invokeMethod<bool>('openVideo', {
            'address': address,
            'headers': headers,
            'position': position.inMilliseconds / 1000,
          }) ??
          false;
    } on PlatformException catch (e) {
      KazumiLogger().e('ExternalPlayer: failed to open a video', error: e);
      return false;
    }
  }
}
