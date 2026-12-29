import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/error_widget.dart';
import 'package:kazumi/request/clients/anilist_client.dart';
import 'package:kazumi/services/network/metered_network_service.dart';
import 'package:kazumi/utils/platform.dart';

/// In place of what AniList didn't send. It says whether that is down to the
/// phone or to AniList, and asks again by itself: as soon as the phone is back
/// online or the app comes back to the front, and every now and then.
class LoadFailedView extends StatefulWidget {
  const LoadFailedView({
    super.key,
    required this.title,
    required this.onRetry,
    this.retriesItself = true,
  });

  final String title;
  final FutureOr<void> Function() onRetry;

  /// Off where the page's own controller already asks again.
  final bool retriesItself;

  @override
  State<LoadFailedView> createState() => _LoadFailedViewState();
}

class _LoadFailedViewState extends State<LoadFailedView> {
  final _offline = MeteredNetworkService.offline;
  AppLifecycleListener? _lifecycle;
  Timer? _timer;
  bool _trying = false;

  @override
  void initState() {
    super.initState();
    _offline.addListener(_connectionChanged);
    if (widget.retriesItself) {
      _lifecycle = AppLifecycleListener(onResume: _again);
      _wait();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle?.dispose();
    _offline.removeListener(_connectionChanged);
    super.dispose();
  }

  void _connectionChanged() {
    setState(() {});
    if (!_offline.value && widget.retriesItself) _again();
  }

  void _wait() => _timer = Timer(AniListClient.instance.rest, _again);

  Future<void> _again() async {
    if (_trying) return;
    _trying = true;
    _timer?.cancel();
    await widget.onRetry();
    _trying = false;
    // Still here, so that didn't work either.
    if (mounted) _wait();
  }

  @override
  Widget build(BuildContext context) {
    final offline = _offline.value;
    return GeneralErrorWidget(
      title: offline ? 'You\'re offline' : widget.title,
      errMsg: offline
          ? 'Starumi carries on as soon as $thisDevice is connected again.'
          : AniListClient.instance.isBusy
              ? 'AniList, which Starumi gets its shows from, is busy. '
                  'Starumi tries again in a moment.'
              : 'AniList, which Starumi gets its shows from, isn\'t '
                  'answering. Starumi keeps trying.',
      onRetry: widget.onRetry,
    );
  }
}
