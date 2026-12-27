import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart';

/// Episode alerts, the look of what iOS opens over the app, such as Files, and
/// which way up the phone is held. See `StarumiNative.swift`.
abstract final class SystemService {
  static const _channel = MethodChannel('starumi/system');

  /// Shows the parts that belong to iOS in the mode chosen for the app. They
  /// would follow the phone, and a dark app would open a white Files.
  static Future<void> setAppearance(ThemeMode mode) async {
    try {
      await _channel.invokeMethod<void>('setAppearance', mode.name);
    } on MissingPluginException {
      // Tests.
    }
  }

  /// Waits until the phone itself is held upright, whichever way up the app is.
  static Future<void> heldUpright() async {
    try {
      await _channel.invokeMethod<void>('heldUpright');
    } on MissingPluginException {
      // Tests.
    }
  }

  /// Asks to send alerts; false when the person says no.
  static Future<bool> allowAlerts() async {
    try {
      return await _channel.invokeMethod<bool>('allowAlerts') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Replaces every waiting alert.
  static Future<void> scheduleAlerts(List<EpisodeAlert> alerts) async {
    try {
      await _channel.invokeMethod<void>('scheduleAlerts', [
        for (final alert in alerts)
          {
            'id': alert.id,
            'title': alert.title,
            'body': alert.body,
            'time': alert.time.millisecondsSinceEpoch ~/ 1000,
          },
      ]);
    } on MissingPluginException {
      // Tests.
    }
  }
}

class EpisodeAlert {
  const EpisodeAlert({
    required this.id,
    required this.title,
    required this.body,
    required this.time,
  });

  final String id;
  final String title;
  final String body;
  final DateTime time;
}
