import 'dart:async';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/bean/widget/loading_indicator.dart';
import 'package:kazumi/pages/player/player_item_panel.dart';
import 'package:kazumi/pages/player/player_keyboard_shortcuts.dart';
import 'package:kazumi/pages/player/player_panel_hold.dart';
import 'package:kazumi/pages/player/player_gesture_detector.dart';
import 'package:kazumi/pages/player/player_screenshot_feedback_overlay.dart';
import 'package:kazumi/pages/player/syncplay_chat.dart';
import 'package:kazumi/utils/constants.dart';
import 'package:kazumi/services/platform/app_window.dart';
import 'package:kazumi/services/platform/phone_pip.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/sync/webdav.dart';
import 'package:kazumi/pages/player/player_controller.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:kazumi/pages/video/episode_labels.dart';
import 'package:kazumi/pages/video/video_controller.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/pages/player/player_item_surface.dart';
import 'package:kazumi/pages/player/small_player.dart';
import 'package:kazumi/utils/platform.dart';
import 'package:mobx/mobx.dart' as mobx;
import 'package:kazumi/services/platform/picture_saver.dart';
import 'package:kazumi/services/player/audio_controller.dart';
import 'package:kazumi/services/player/skip_times.dart';

class PlayerItem extends StatefulWidget {
  const PlayerItem({
    super.key,
    required this.playerController,
    required this.videoPageController,
    required this.fillsWindow,
    required this.openPane,
    required this.changeEpisode,
    required this.onBackPressed,
    required this.keyboardFocus,
    this.disableAnimations = false,
  });

  final PlayerController playerController;
  final VideoPageController videoPageController;
  final bool fillsWindow;
  final ValueChanged<PlayerPane> openPane;
  final Future<void> Function(int episode) changeEpisode;
  final VoidCallback onBackPressed;
  final FocusNode keyboardFocus;
  final bool disableAnimations;

  @override
  State<PlayerItem> createState() => _PlayerItemState();
}

class _PlayerItemState extends State<PlayerItem>
    with
        WidgetsBindingObserver,
        TickerProviderStateMixin,
        KazumiDialogOwner {
  late final PlayerController playerController;
  late final VideoPageController videoPageController =
      widget.videoPageController;
  AudioController get _audioController => playerController.audioController;
  late final Map<String, PlayerShortcutAction> keyboardActions;
  late final Map<String, PlayerLongPressShortcutActions>
      keyboardLongPressActions;

  late bool webDavEnable;
  late bool webDavEnableHistory;

  late bool autoPlayNext;
  late bool skipOpenings;
  late bool backgroundPlayback;
  late bool brightnessVolumeGesture;

  // Auto-hide delay in milliseconds.
  late int playerControllerLayerDisappearTime;

  Timer? hideTimer;
  Timer? playerTimer;
  Timer? _adjustmentHudHideTimer;
  final Set<PlayerPanelHold> _playerPanelHolds = <PlayerPanelHold>{};
  int _openPlayerMenuCount = 0;
  PlayerPanelHold? _progressBarDragHold;

  late final AnimationController _panelVisibilityController;
  late final AnimationController _screenshotFeedbackController;
  late final Animation<double> _screenshotFeedbackAnimation;

  double lastPlayerSpeed = 1.0;
  late double longPressPlaySpeed;
  late mobx.ReactionDisposer _fullscreenListener;
  late mobx.ReactionDisposer _paneListener;
  late mobx.ReactionDisposer _subtitleListener;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.paused && !backgroundPlayback) {
      final pip = PhonePip.instance;
      if (pip.isActive.value || pip.opensOnLeaving) {
        // iOS may not open the small window after all, as in a call.
        await Future<void>.delayed(const Duration(seconds: 2));
        if (!mounted ||
            pip.isActive.value ||
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed) {
          return;
        }
      }
      if (playerController.playback.mediaPlayer != null &&
          playerController.playback.playerPlaying) {
        try {
          await playerController.pause(enableSync: false);
        } catch (_) {}
      }
    }
  }

  /// Closed to the icon beside the clock, where nobody could pause it.
  void _pauseWhenHidden() {
    if (AppWindow.instance.hidden.value &&
        playerController.playback.playerPlaying) {
      unawaited(playerController.pause(enableSync: false));
    }
  }

  void _initKeyboardActions() {
    keyboardActions = {
      'playorpause': () => playerController.playOrPause(),
      'forward': handleShortcutForwardDown,
      'rewind': handleShortcutRewind,
      'next': _playNext,
      'prev': _playPrevious,
      'volumeup': () => handleShortcutVolumeChange('up'),
      'volumedown': () => handleShortcutVolumeChange('down'),
      'togglemute': () => handleShortcutVolumeChange('mute'),
      'fullscreen': () => handleShortcutFullscreen(),
      'screenshot': handleScreenshot,
      'skip': skipOP,
      'exitfullscreen': () => handleShortcutExitFullscreen(),
      'speed1': () => setPlaybackSpeed(1.0),
      'speed2': () => setPlaybackSpeed(2.0),
      'speed3': () => setPlaybackSpeed(3.0),
      'speedup': () => handleSpeedChange('up'),
      'speeddown': () => handleSpeedChange('down'),
    };
    keyboardLongPressActions = {
      'forward': PlayerLongPressShortcutActions(
        onRepeat: handleShortcutForwardRepeat,
        onRelease: handleShortcutForwardUp,
      ),
    };
  }

  void _playNext() {
    if (videoPageController.loading) return;
    final next =
        videoPageController.episodeAfter(videoPageController.selectedEpisode);
    if (next == null) {
      KazumiDialog.showToast(message: 'This is the last video you\'ve added');
      return;
    }
    _playOther(next);
  }

  void _playPrevious() {
    if (videoPageController.loading) return;
    final previous =
        videoPageController.episodeBefore(videoPageController.selectedEpisode);
    if (previous == null) {
      KazumiDialog.showToast(message: 'This is the first video you\'ve added');
      return;
    }
    _playOther(previous);
  }

  void _playOther(int episode) => unawaited(widget.changeEpisode(episode));

  Future<void> handleShortcutRewind() async {
    try {
      await _seekWithPlayerTimer(
        () => playerController.seekBy(
          Duration(seconds: -playerController.playback.arrowKeySkipTime),
        ),
      );
    } catch (e) {
      KazumiLogger().e('PlayerController: seek failed', error: e);
    }
  }

  void handleShortcutForwardDown() {
    lastPlayerSpeed = playerController.playback.playerSpeed;
  }

  Future<void> handleShortcutForwardRepeat() async {
    final double defaultShortcutForwardPlaySpeed =
        GStorage.getSetting(SettingsKeys.defaultShortcutForwardPlaySpeed);
    if (playerController.playback.playerSpeed <
        defaultShortcutForwardPlaySpeed) {
      playerController.panel.showPlaySpeed = true;
      await setPlaybackSpeed(defaultShortcutForwardPlaySpeed);
    }
  }

  Future<void> handleShortcutForwardUp() async {
    if (playerController.panel.showPlaySpeed) {
      playerController.panel.showPlaySpeed = false;
      await setPlaybackSpeed(lastPlayerSpeed);
    } else {
      try {
        await _seekWithPlayerTimer(
          () => playerController.seekBy(
            Duration(seconds: playerController.playback.arrowKeySkipTime),
          ),
        );
      } catch (e) {
        KazumiLogger().e('PlayerController: seek failed', error: e);
      }
    }
  }

  void handleShortcutFullscreen() {
    handleFullscreen();
  }

  void handleShortcutExitFullscreen() {
    if (_isSmall) return handleSmallWindow();
    if (playerController.panel.pane != null) {
      playerController.panel.pane = null;
      return;
    }
    if (videoPageController.isFullscreen) {
      unawaited(videoPageController.fullscreen.setFullscreen(false));
    } else if (isDesktop) {
      widget.onBackPressed();
    }
  }

  DateTime _lastClick = DateTime(0);
  Offset _mouse = Offset.zero;
  bool _isMouseHidden = false;

  /// A click plays or pauses at once. When it turns out to be the first of two
  /// it is taken back, and the video fills the screen.
  void _clickPicture() {
    final now = DateTime.now();
    final isSecond =
        now.difference(_lastClick) < const Duration(milliseconds: 320);
    _lastClick = isSecond ? DateTime(0) : now;
    unawaited(playerController.playOrPause());
    if (isSecond) handleFullscreen();
  }

  /// The controls come with the mouse and leave a while after it stops.
  void _moveMouse(PointerHoverEvent event) {
    // One that lies still also reports itself when what is under it changes.
    if ((event.position - _mouse).distance < 2) return;
    _mouse = event.position;
    if (playerController.panel.pane == null && !_isSmall) showVideoController();
  }

  void _scrollVolume(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    // A notch, which comes in many small parts, is about five.
    playerController.setVolumeDuringGesture(
        playerController.playback.volume - event.scrollDelta.dy / 20);
    _showVolumeAdjustmentHud();
    _scheduleAdjustmentHudHide(delay: const Duration(seconds: 1));
  }

  Widget _withMouse(Widget child) => !isDesktop
      ? child
      : Observer(
          builder: (_) {
            final panel = playerController.panel;
            _isMouseHidden = !panel.showVideoController && panel.pane == null;
            return MouseRegion(
              cursor: _isMouseHidden
                  ? SystemMouseCursors.none
                  : MouseCursor.defer,
              onHover: _moveMouse,
              onExit: (_) => hideVideoController(),
              child: child,
            );
          },
        );

  void _toggleVideoController() {
    if (playerController.panel.showVideoController) {
      hideVideoController();
    } else {
      showVideoController();
    }
  }

  void _cancelAdjustmentHudHideTimer() {
    _adjustmentHudHideTimer?.cancel();
    _adjustmentHudHideTimer = null;
  }

  void _showVolumeAdjustmentHud() {
    _cancelAdjustmentHudHideTimer();
    playerController.panel.showBrightness = false;
    playerController.panel.showVolume = true;
  }

  void _showBrightnessAdjustmentHud() {
    _cancelAdjustmentHudHideTimer();
    playerController.panel.showVolume = false;
    playerController.panel.showBrightness = true;
  }

  void _scheduleAdjustmentHudHide({
    Duration delay = const Duration(milliseconds: 650),
  }) {
    _cancelAdjustmentHudHideTimer();
    _adjustmentHudHideTimer = Timer(delay, () {
      if (mounted) {
        playerController.panel.showVolume = false;
        playerController.panel.showBrightness = false;
      }
      _adjustmentHudHideTimer = null;
    });
  }

  void _finishAdjustmentGesture() {
    if (!brightnessVolumeGesture) {
      return;
    }
    if (playerController.panel.volumeSeeking) {
      playerController.panel.volumeSeeking = false;
      unawaited(playerController.finishVolumeGesture());
    }
    if (playerController.panel.brightnessSeeking) {
      playerController.panel.brightnessSeeking = false;
    }
    _scheduleAdjustmentHudHide();
  }

  Future<void> skipOP() async {
    await playerController.seekBy(
      Duration(seconds: playerController.playback.buttonSkipTime),
    );
  }

  /// Those that were skipped once. Whoever goes back wants to see them.
  final _skipped = <SkipPart>{};

  Future<void> _skipPart(SkipPart part) async {
    _skipped.add(part);
    unawaited(HapticFeedback.lightImpact());
    await playerController.seek(part.end);
  }

  void _skipByItself() {
    if (!skipOpenings ||
        !playerController.playback.playerPlaying ||
        // The others in the room may want to see it.
        playerController.syncplay.hasSession) {
      return;
    }
    final position = playerController.playback.playerPosition;
    final part = playerController.skipParts.value
        .where((part) => part.holds(position) && !_skipped.contains(part))
        .firstOrNull;
    if (part == null) return;
    unawaited(_skipPart(part));
    KazumiDialog.showToast(message: part.kind.done);
  }

  /// The small window has no controls that they would have to make room for. No
  /// frame is drawn on the way out of the app, so nothing may wait for one.
  void _phonePipChanged() {
    if (!mounted) return;
    if (PhonePip.instance.isActive.value) {
      playerController.playback.tracks.lift(0);
    } else {
      _placeSubtitles();
    }
  }

  /// Keeps the subtitles clear of the controls.
  void _placeSubtitles() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final box = mounted ? context.findRenderObject() : null;
      if (box is! RenderBox || !box.hasSize) return;
      final panel = playerController.panel;
      final picture = playerController.playback.videoController?.rect.value;
      if (!panel.showVideoController ||
          panel.lockPanel ||
          PhonePip.instance.isActive.value ||
          picture == null ||
          picture.isEmpty) {
        playerController.playback.tracks.lift(0);
        return;
      }
      final size = box.size;
      final compact = PlayerItemPanel.isCompact(context, size.width);
      final shown = applyBoxFit(
              panel.aspectRatioMode.fit, picture.size, size)
          .destination
          .height;
      final controls = PlayerItemPanel.heightAtBottom(
        compact: compact,
        home: !compact && widget.fillsWindow
            ? MediaQuery.paddingOf(context).bottom
            : 0,
      );
      // They have a margin of their own already.
      playerController.playback.tracks.lift(
          ((controls - (size.height - shown) / 2) / shown - 0.025)
              .clamp(0.0, 0.4));
    });
  }

  Future<void> _syncHistoryWithWebDav() async {
    if (webDavEnable && webDavEnableHistory) {
      try {
        var webDav = WebDav();
        await webDav.syncHistory();
      } catch (e) {
        KazumiLogger().w('WebDav: auto history sync failed', error: e);
      }
    }
  }

  Future<void> _bindAudioService() async {
    try {
      await _audioController.bindCallbacks(
        onPlay: () => playerController.play(),
        onPause: () => playerController.pause(),
        onSkipToNext: () async => _playNext(),
        onSkipToPrevious: () async => _playPrevious(),
        onSeek: (position) => playerController.seek(position),
        artworkUrl: videoPageController.bangumiItem.images['large'],
      );
      _syncAudioServiceState();
    } catch (e) {
      KazumiLogger().w('AudioController: failed to bind callbacks', error: e);
    }
  }

  void _syncAudioServiceState() {
    try {
      if (playerController.playback.duration <= Duration.zero) return;
      final episode = videoPageController.playbackEpisode;
      final episodes = videoPageController.episodes;

      unawaited(
        _audioController.updateSession(
          mediaId: '${videoPageController.bangumiItem.id}_$episode',
          title: videoPageController.title,
          artist: episodeTitle(episode, videoPageController.nameOf(episode)),
          duration: playerController.playback.duration,
          playing: playerController.playback.playing,
          loading: playerController.playback.loading,
          buffering: playerController.playback.isBuffering,
          completed: playerController.playback.completed,
          updatePosition: playerController.playback.currentPosition,
          bufferedPosition: playerController.playback.buffer,
          speed: playerController.playback.playerSpeed,
          queueIndex: episodes.indexWhere((other) => other.number == episode),
          canSkipToNext: videoPageController.episodeAfter(episode) != null,
          canSkipToPrevious: videoPageController.episodeBefore(episode) != null,
        ),
      );
    } catch (e) {
      KazumiLogger()
          .w('AudioController: failed to sync playback state', error: e);
    }
  }

  void _handleFullscreenChange() async {
    playerController.panel.lockPanel = false;
    _releasePlayerPanelHolds();

    await _syncHistoryWithWebDav();
  }

  void handleProgressBarDragStart() {
    _beginInteractiveSeek();
    _syncAudioServiceState();
    _progressBarDragHold = acquirePlayerPanelHold();
  }

  void handleProgressBarDragEnd(bool cancelled) {
    unawaited(_finishInteractiveSeek(cancelled: cancelled));
  }

  void _beginInteractiveSeek() {
    _progressBarDragHold?.release();
    _progressBarDragHold = null;
    playerTimer?.cancel();
    playerController.seeking.beginInteractiveSeek();
  }

  Future<void> _finishInteractiveSeek({bool cancelled = false}) async {
    var completed = false;
    try {
      completed = await playerController.seeking
          .finishInteractiveSeek(cancelled: cancelled);
    } catch (e) {
      KazumiLogger().e('PlayerController: interactive seek failed', error: e);
    }
    if (!mounted ||
        (!completed && playerController.seeking.hasActiveInteractiveSeek)) {
      return;
    }
    _progressBarDragHold?.release();
    _progressBarDragHold = null;
    if (completed) {
      _syncAudioServiceState();
    }
    _restartPlayerTimer();
  }

  void _restartPlayerTimer() {
    playerTimer?.cancel();
    playerTimer = getPlayerTimer();
  }

  Future<void> _seekWithPlayerTimer(
    Future<void> Function() seekAction,
  ) async {
    playerTimer?.cancel();
    try {
      await seekAction();
    } finally {
      if (mounted) {
        _restartPlayerTimer();
      }
    }
  }

  Future<void> handleScreenshot() async {
    if (!mounted) return;
    _playScreenshotFeedback();
    try {
      final screenshot = await playerController.screenshotPng();
      if (!mounted) return;
      if (screenshot == null || screenshot.isEmpty) {
        KazumiDialog.showToast(message: 'Screenshot failed: no picture');
        return;
      }
      final failure = await savePicture(
        screenshot,
        name: 'Starumi ${DateTime.timestamp().millisecondsSinceEpoch}',
      );
      if (!mounted) return;
      if (failure != null) {
        KazumiDialog.showToast(message: 'Couldn\'t save the screenshot: $failure');
      } else if (isDesktop) {
        KazumiDialog.showToast(message: 'Saved in Pictures, Starumi');
      }
    } catch (e) {
      if (mounted) KazumiDialog.showToast(message: 'Screenshot failed: $e');
    }
  }

  void _playScreenshotFeedback() {
    if (!mounted ||
        widget.disableAnimations ||
        MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    _screenshotFeedbackController.forward(from: 0);
  }

  void handleFullscreen() {
    if (_isSmall) return handleSmallWindow();
    unawaited(videoPageController.fullscreen.toggle());
  }

  bool get _canHidePlayerPanel =>
      playerController.panel.canHidePlayerPanel && _playerPanelHolds.isEmpty;

  /// The controls make room for a pane and come back after it.
  void _handlePaneChange(bool isOpen) {
    if (isOpen) {
      _hideControls();
    } else {
      showVideoController();
      widget.keyboardFocus.requestFocus();
    }
  }

  void showVideoController({bool restartHideTimer = true}) {
    if (widget.disableAnimations) {
      _panelVisibilityController.value = 1;
    } else if (!_panelVisibilityController.isForwardOrCompleted) {
      _panelVisibilityController.forward();
    }
    playerController.panel.showVideoController = true;
    _placeSubtitles();
    if (restartHideTimer && _canHidePlayerPanel) {
      _startHideTimer();
    }
  }

  void hideVideoController() {
    if (_canHidePlayerPanel) _hideControls();
  }

  void _hideControls() {
    if (widget.disableAnimations) {
      _panelVisibilityController.value = 0;
    } else {
      _panelVisibilityController.reverse();
    }
    _cancelHideTimer();
    playerController.panel.showVideoController = false;
    _placeSubtitles();
  }

  PlayerPanelHold acquirePlayerPanelHold() {
    late final PlayerPanelHold hold;
    hold = PlayerPanelHold(
      onRelease: () {
        _playerPanelHolds.remove(hold);
        if (_playerPanelHolds.isNotEmpty) {
          return;
        }
        playerController.panel.canHidePlayerPanel = true;
        _startHideTimer();
      },
    );
    _playerPanelHolds.add(hold);
    playerController.panel.canHidePlayerPanel = false;
    _cancelHideTimer();
    showVideoController(restartHideTimer: false);
    return hold;
  }

  void _handlePlayerMenuVisibilityChanged(bool isOpen) {
    if (isOpen) {
      _openPlayerMenuCount++;
    } else if (_openPlayerMenuCount > 0) {
      _openPlayerMenuCount--;
    }
  }

  // Fullscreen and system overlays can dispose controls before their holds are released.
  void _releasePlayerPanelHolds() {
    for (final hold in _playerPanelHolds.toList()) {
      hold.releaseSilently();
    }
    _playerPanelHolds.clear();
    _progressBarDragHold = null;
    playerController.panel.canHidePlayerPanel = true;
    _startHideTimer();
  }

  Future<void> setPlaybackSpeed(double speed) async {
    await playerController.setPlaybackSpeed(speed);
  }

  Future<void> handleSpeedChange(String type) async {
    try {
      final currentSpeed = playerController.playback.playerSpeed;
      int index = defaultPlaySpeedList.indexOf(currentSpeed);
      if (type == "up") {
        if (index < defaultPlaySpeedList.length - 1) {
          index++;
          setPlaybackSpeed(defaultPlaySpeedList[index]);
        } else {
          KazumiDialog.showToast(message: 'That\'s the fastest speed');
        }
      } else if (type == "down") {
        if (index > 0) {
          index--;
          setPlaybackSpeed(defaultPlaySpeedList[index]);
        } else {
          KazumiDialog.showToast(message: 'That\'s the slowest speed');
        }
      }
    } catch (e) {
      KazumiLogger().e('PlayerController: speed change failed', error: e);
    }
  }

  Future<void> handleShortcutVolumeChange(String type) async {
    try {
      switch (type) {
        case 'up':
          await playerController
              .setVolume(playerController.playback.volume + 10);
          break;
        case 'down':
          await playerController
              .setVolume(playerController.playback.volume - 10);
          break;
        case 'mute':
          await playerController.toggleMute();
          break;
        default:
          return;
      }
      _showVolumeAdjustmentHud();
      _scheduleAdjustmentHudHide(delay: const Duration(seconds: 1));
    } catch (e) {
      KazumiLogger().e('PlayerController: volume change failed', error: e);
    }
  }

  Future<void> setBrightness(double value) async {
    try {
      await ScreenBrightnessPlatform.instance
          .setApplicationScreenBrightness(value);
    } catch (_) {}
  }

  void _startHideTimer() {
    _cancelHideTimer();
    if (!_canHidePlayerPanel) {
      return;
    }
    hideTimer =
        Timer(Duration(milliseconds: playerControllerLayerDisappearTime), () {
      if (mounted) {
        hideVideoController();
      }
      hideTimer = null;
    });
  }

  void _cancelHideTimer() {
    hideTimer?.cancel();
    hideTimer = null;
  }

  Timer getPlayerTimer() {
    return Timer.periodic(const Duration(seconds: 1), (timer) {
      playerController.syncPlaybackState();
      _syncAudioServiceState();
      _skipByItself();
      if (!isDesktop && !playerController.panel.brightnessSeeking) {
        ScreenBrightnessPlatform.instance.application.then((value) {
          if (!mounted) return;
          playerController.panel.brightness = value;
        });
      }
      if (playerController.playback.playerPlaying) {
        videoPageController.rememberProgress(
          playerController.playback.playerPosition,
          of: playerController.playback.playerDuration,
        );
      }
      if (playerController.playback.completed && !videoPageController.loading) {
        final next = videoPageController.playbackEpisode + 1;
        if (playerController.playback.resumedNearEnd) {
          // Replay stale near-end resumes instead of advancing to the next episode.
          unawaited(playerController.playback.restartFromBeginning());
        } else if (autoPlayNext &&
            // A gap would give away what happens in between.
            videoPageController
                    .episodeAfter(videoPageController.playbackEpisode) ==
                next) {
          playerTimer?.cancel();
          _playOther(next);
        }
      }
      playerController.setSyncPlayCurrentPosition();
    });
  }

  Future<void> _openPhonePip() async {
    if (!await PhonePip.instance.start()) {
      KazumiDialog.showToast(
          message: 'Picture in picture isn\'t ready. Try again in a moment');
    }
  }

  bool get _isSmall => AppWindow.instance.small.value;

  void _smallChanged() {
    if (!mounted) return;
    setState(() {});
    if (_isSmall) {
      _hideControls();
    } else {
      showVideoController();
    }
  }

  /// Plays in a small window on top of the other apps.
  void handleSmallWindow() {
    if (!isDesktop) return unawaited(_openPhonePip());
    playerController.panel.pane = null;
    unawaited(() async {
      if (videoPageController.isFullscreen) {
        await videoPageController.fullscreen.setFullscreen(false);
      }
      final picture = playerController.playback.videoSize;
      await AppWindow.instance.setSmall(!_isSmall,
          shape: picture.isEmpty
              ? 16 / 9
              : (picture.width / picture.height).clamp(1.0, 2.4));
    }());
  }

  @override
  void initState() {
    super.initState();
    playerController = widget.playerController;
    _initKeyboardActions();
    _fullscreenListener = mobx.reaction<bool>(
      (_) => videoPageController.isFullscreen,
      (_) {
        _handleFullscreenChange();
      },
    );
    _paneListener = mobx.reaction<bool>(
      (_) => playerController.panel.pane != null,
      _handlePaneChange,
    );
    _subtitleListener = mobx.reaction<Object>(
      (_) => (
        playerController.panel.lockPanel,
        playerController.panel.aspectRatioMode,
      ),
      (_) => _placeSubtitles(),
    );
    WidgetsBinding.instance.addObserver(this);
    AppWindow.instance.hidden.addListener(_pauseWhenHidden);
    AppWindow.instance.small.addListener(_smallChanged);
    PhonePip.instance.isActive.addListener(_phonePipChanged);
    _panelVisibilityController = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );
    _screenshotFeedbackController = AnimationController(
      duration: const Duration(milliseconds: 420),
      vsync: this,
    );
    _screenshotFeedbackAnimation = CurvedAnimation(
      parent: _screenshotFeedbackController,
      curve: Curves.linear,
    );
    webDavEnable = GStorage.getSetting(SettingsKeys.webDavEnable);
    webDavEnableHistory = GStorage.getSetting(SettingsKeys.webDavEnableHistory);
    autoPlayNext = GStorage.getSetting(SettingsKeys.autoPlayNext);
    skipOpenings = GStorage.getSetting(SettingsKeys.skipOpenings);
    backgroundPlayback = GStorage.getSetting(SettingsKeys.backgroundPlayback);
    brightnessVolumeGesture =
        GStorage.getSetting(SettingsKeys.brightnessVolumeGesture);
    playerControllerLayerDisappearTime =
        GStorage.getSetting(SettingsKeys.playerControllerLayerDisappearTime);
    longPressPlaySpeed =
        GStorage.getSetting(SettingsKeys.defaultShortcutForwardPlaySpeed);
    unawaited(_bindAudioService());
    playerTimer = getPlayerTimer();
    // A pane may be open since before the video was there.
    if (playerController.panel.pane == null) {
      showVideoController();
    } else {
      _hideControls();
    }
  }

  @override
  void dispose() {
    // The route-scoped PlayerController owns playback disposal.
    _fullscreenListener();
    _paneListener();
    _subtitleListener();
    WidgetsBinding.instance.removeObserver(this);
    AppWindow.instance.hidden.removeListener(_pauseWhenHidden);
    AppWindow.instance.small.removeListener(_smallChanged);
    PhonePip.instance.isActive.removeListener(_phonePipChanged);
    playerController.seeking.invalidateInteractiveSeek();
    playerTimer?.cancel();
    hideTimer?.cancel();
    _adjustmentHudHideTimer?.cancel();
    _panelVisibilityController.dispose();
    _screenshotFeedbackController.dispose();
    playerController.panel.reset();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Observer(
      builder: (context) {
        return _withMouse(ClipRect(
          child: Container(
            color: Colors.black,
            child: SizedBox.expand(
                  child: Stack(alignment: Alignment.center, children: [
                    PlayerKeyboardShortcuts(
                      focusScopeNode: widget.keyboardFocus,
                      actions: keyboardActions,
                      longPressActions: keyboardLongPressActions,
                      isBlocked: () => _openPlayerMenuCount > 0,
                    ),
                    Center(
                      child: PlayerItemSurface(
                        playerController: playerController,
                      ),
                    ),
                    ((playerController.playback.isBuffering ||
                                videoPageController.loading) &&
                            // The glass play button shows it otherwise.
                            (isDesktop ||
                                !playerController.panel.showVideoController))
                        ? const Positioned.fill(
                            child: Center(
                              child: LoadingIndicator(color: Colors.white),
                            ),
                          )
                        : Container(),
                    if (isDesktop)
                      Listener(
                        onPointerSignal: _scrollVolume,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _clickPicture,
                          child: const SizedBox.expand(),
                        ),
                      )
                    else
                    GestureDetector(
                      onTap: _toggleVideoController,
                      onDoubleTap: playerController.panel.lockPanel
                          ? null
                          : playerController.playOrPause,
                      onLongPressStart: (_) {
                        if (playerController.panel.lockPanel) {
                          return;
                        }
                        setState(() {
                          playerController.panel.showPlaySpeed = true;
                        });
                        lastPlayerSpeed = playerController.playback.playerSpeed;
                        setPlaybackSpeed(longPressPlaySpeed);
                      },
                      onLongPressEnd: (_) {
                        if (playerController.panel.lockPanel) {
                          return;
                        }
                        setState(() {
                          playerController.panel.showPlaySpeed = false;
                        });
                        setPlaybackSpeed(lastPlayerSpeed);
                      },
                      child: Container(
                        color: Colors.transparent,
                        width: double.infinity,
                        height: double.infinity,
                      ),
                    ),
                    Positioned.fill(
                      child: SafeArea(
                        top: false,
                        bottom: false,
                        left: widget.fillsWindow,
                        right: widget.fillsWindow,
                        child: SyncPlayChatOverlay(
                          messages: playerController.syncplay.chatStream,
                          controlsVisible:
                              playerController.panel.showVideoController &&
                                  !playerController.panel.lockPanel,
                          disableAnimations: widget.disableAnimations,
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: PlayerScreenshotFeedbackOverlay(
                        animation: _screenshotFeedbackAnimation,
                      ),
                    ),
                    if (!isDesktop)
                      const Positioned.fill(child: _InSmallWindow()),
                    if (_isSmall)
                      Positioned.fill(
                        child: SmallPlayer(playerController: playerController),
                      )
                    else
                    PlayerItemPanel(
                      fillsWindow: widget.fillsWindow,
                      playerController: playerController,
                      videoPageController: videoPageController,
                      onBackPressed: widget.onBackPressed,
                      openPane: widget.openPane,
                      handleFullscreen: handleFullscreen,
                      handleSmallWindow: handleSmallWindow,
                      handleScreenShot: handleScreenshot,
                      handleProgressBarDragStart: handleProgressBarDragStart,
                      handleProgressBarDragEnd: handleProgressBarDragEnd,
                      onNextEpisode: _playNext,
                      panelVisibilityController: _panelVisibilityController,
                      keyboardFocus: widget.keyboardFocus,
                      acquirePlayerPanelHold: acquirePlayerPanelHold,
                      onMenuVisibilityChanged:
                          _handlePlayerMenuVisibilityChanged,
                      disableAnimations: widget.disableAnimations,
                      skipOP: skipOP,
                      skipPart: _skipPart,
                    ),
                    if (!isDesktop)
                    Positioned.fill(
                      left: 16,
                      top: 25,
                      right: 15,
                      bottom: 15,
                      child: playerController.panel.lockPanel
                          ? Container()
                          : PlayerGestureDetector(
                              onSeekStart: () {
                                playerController.panel.seekDirection = 0;
                                playerController.panel.seekCancelPending = false;
                                _beginInteractiveSeek();
                              },
                              onSeekUpdate: (delta, cancelPending) {
                                playerController.panel.showSeekTime = true;
                                playerController.panel.seekCancelPending =
                                    cancelPending;
                                if (delta == 0) return;
                                playerController.panel.seekDirection =
                                    delta > 0 ? 1 : -1;
                                final double scale =
                                    180000 / MediaQuery.sizeOf(context).width;
                                playerController.seeking.updateInteractiveSeek(
                                  playerController.playback.currentPosition +
                                      Duration(
                                        milliseconds:
                                            (delta * scale).round(),
                                      ),
                                );
                              },
                              onSeekEnd: (cancelled) {
                                playerController.panel.showSeekTime = false;
                                playerController.panel.seekCancelPending = false;
                                playerController.panel.seekDirection = 0;
                                unawaited(
                                  _finishInteractiveSeek(cancelled: cancelled),
                                );
                              },
                              onVerticalDragUpdate:
                                  (DragUpdateDetails details) async {
                                if (!brightnessVolumeGesture) {
                                  return;
                                }
                                final double totalWidth =
                                    MediaQuery.sizeOf(context).width;
                                final double totalHeight =
                                    MediaQuery.sizeOf(context).height;
                                final double tapPosition =
                                    details.localPosition.dx;
                                final double sectionWidth = totalWidth / 2;
                                final double delta = details.delta.dy;

                                if (tapPosition < sectionWidth) {
                                  playerController.panel.brightnessSeeking =
                                      true;
                                  _showBrightnessAdjustmentHud();
                                  final double level = (totalHeight) * 2;
                                  final double brightness =
                                      playerController.panel.brightness -
                                          delta / level;
                                  final double result =
                                      brightness.clamp(0.0, 1.0);
                                  setBrightness(result);
                                  playerController.panel.brightness = result;
                                } else {
                                  _showVolumeAdjustmentHud();
                                  if (!playerController.panel.volumeSeeking) {
                                    playerController.panel.volumeSeeking = true;
                                    playerController.playback
                                        .invalidatePreciseVolume();
                                  }
                                  final double baseVolume = playerController
                                              .playback.preciseVolume >=
                                          0
                                      ? playerController.playback.preciseVolume
                                      : playerController.playback.volume;
                                  final double level = (totalHeight) * 0.03;
                                  final double volume =
                                      baseVolume - delta / level;
                                  playerController
                                      .setVolumeDuringGesture(volume);
                                }
                              },
                              onVerticalDragEnd: (_) {
                                _finishAdjustmentGesture();
                              },
                              onVerticalDragCancel: () {
                                _finishAdjustmentGesture();
                              },
                            ),
                    ),
                  ]),
            ),
          ),
        ));
      },
    );
  }
}

/// Lies on the picture while that is in the small window of the phone.
class _InSmallWindow extends StatelessWidget {
  const _InSmallWindow();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: PhonePip.instance.isActive,
        builder: (context, isActive, child) =>
            isActive ? child! : const SizedBox.shrink(),
        child: ColoredBox(
          color: Colors.black,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SFIcon(SF.pip, size: 34, color: Colors.white70),
                const SizedBox(height: 10),
                Text(
                  'Playing in picture in picture',
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: Colors.white70),
                ),
                TextButton(
                  onPressed: PhonePip.instance.stop,
                  child: const Text('Bring it back'),
                ),
              ],
            ),
          ),
        ),
      );
}
