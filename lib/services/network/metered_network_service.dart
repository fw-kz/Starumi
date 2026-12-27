import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:kazumi/services/logging/logger.dart';

class MeteredNetworkService {
  MeteredNetworkService._();

  static final ValueNotifier<bool> _metered = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> _offline = ValueNotifier<bool>(false);
  static Timer? _offlineTimer;
  static StreamSubscription<List<ConnectivityResult>>? _subscription;
  static int _revision = 0;

  static bool get isMetered => _metered.value;

  static ValueListenable<bool> get listenable => _metered;

  /// Whether the phone itself says that it has no connection of any kind. Only
  /// good for telling why something failed: it may say so by mistake.
  static ValueListenable<bool> get offline => _offline;

  static Future<void> refresh() async {
    final revision = ++_revision;
    try {
      // Reset event deduplication after missed background network changes.
      final previous = _subscription;
      _subscription = null;
      await previous?.cancel();
      if (revision != _revision) return;
      _subscription = Connectivity().onConnectivityChanged.listen(
        (results) {
          _revision++;
          _apply(results);
        },
        onError: (Object error) {
          KazumiLogger().w('Network: stopped watching the network type $error');
        },
      );
      final results = await Connectivity()
          .checkConnectivity()
          .timeout(const Duration(seconds: 3));
      // Discard queries superseded by a refresh or a network event.
      if (revision == _revision) {
        _apply(results);
      }
    } catch (error) {
      KazumiLogger().w('Network: couldn\'t read the network type, keeping the last one $error');
    }
  }

  static void _apply(List<ConnectivityResult> results) {
    _applyOffline(results);
    final metered = _isMetered(results);
    if (metered == null || metered == _metered.value) {
      return;
    }
    KazumiLogger()
        .i(metered ? 'Network: switched to mobile data' : 'Network: switched to Wi-Fi or LAN');
    _metered.value = metered;
  }

  static void _applyOffline(List<ConnectivityResult> results) {
    _offlineTimer?.cancel();
    if (results.any((result) => result != ConnectivityResult.none)) {
      _offline.value = false;
      return;
    }
    // iOS answers "none" for a moment each time the app starts to watch.
    _offlineTimer =
        Timer(const Duration(seconds: 1), () => _offline.value = true);
  }

  // WLAN wins during handovers; unknown transports retain the last known state.
  static bool? _isMetered(List<ConnectivityResult> results) {
    if (results.contains(ConnectivityResult.wifi) ||
        results.contains(ConnectivityResult.ethernet)) {
      return false;
    }
    if (results.contains(ConnectivityResult.mobile)) {
      return true;
    }
    return null;
  }
}
