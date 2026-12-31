import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:kazumi/bean/widget/loading_indicator.dart';
import 'package:kazumi/bean/dialog/app_alert.dart';
import 'package:kazumi/bean/widget/collect_button.dart';
import 'package:kazumi/bean/widget/glass_menu_button.dart';
import 'package:kazumi/bean/widget/play_pause_icon.dart';
import 'package:kazumi/bean/widget/press_dim.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/bean/widget/coloured.dart';
import 'package:kazumi/pages/player/controller/player_super_resolution.dart';
import 'package:kazumi/pages/player/controller/player_aspect_ratio.dart';
import 'package:kazumi/pages/player/player_controller.dart';
import 'package:kazumi/pages/player/player_buttons.dart';
import 'package:kazumi/pages/player/player_hud.dart';
import 'package:kazumi/pages/player/player_panel_hold.dart';
import 'package:kazumi/pages/player/player_progress_bar.dart';
import 'package:kazumi/pages/player/syncplay_chat.dart';
import 'package:kazumi/pages/video/episode_labels.dart';
import 'package:kazumi/pages/video/video_controller.dart';
import 'package:kazumi/services/platform/phone_pip.dart';
import 'package:kazumi/services/player/skip_times.dart';
import 'package:kazumi/utils/platform.dart';

/// The controls on the picture.
class PlayerItemPanel extends StatefulWidget {
  const PlayerItemPanel({
    super.key,
    required this.playerController,
    required this.videoPageController,
    required this.fillsWindow,
    required this.onBackPressed,
    required this.openPane,
    required this.handleFullscreen,
    required this.handleSmallWindow,
    required this.handleScreenShot,
    required this.onNextEpisode,
    required this.handleProgressBarDragStart,
    required this.handleProgressBarDragEnd,
    required this.panelVisibilityController,
    required this.keyboardFocus,
    required this.acquirePlayerPanelHold,
    required this.onMenuVisibilityChanged,
    required this.skipOP,
    required this.skipPart,
    this.disableAnimations = false,
  });

  final PlayerController playerController;
  final VideoPageController videoPageController;
  final bool fillsWindow;
  final VoidCallback onBackPressed;
  final ValueChanged<PlayerPane> openPane;
  final VoidCallback handleFullscreen;

  /// Picture in picture.
  final VoidCallback handleSmallWindow;
  final VoidCallback handleScreenShot;
  final VoidCallback handleProgressBarDragStart;
  final void Function(bool cancelled) handleProgressBarDragEnd;
  final AnimationController panelVisibilityController;
  final FocusNode keyboardFocus;
  final PlayerPanelHold Function() acquirePlayerPanelHold;
  final ValueChanged<bool> onMenuVisibilityChanged;
  final VoidCallback onNextEpisode;
  final VoidCallback skipOP;
  final ValueChanged<SkipPart> skipPart;
  final bool disableAnimations;

  /// How much of the height the controls at the bottom take.
  static double heightAtBottom({required bool compact, required double home}) =>
      compact ? 8 + 34 : home.clamp(14, 40) + 38 + 10 + 46;

  /// Whether a player this wide only has room for the most important ones.
  static bool isCompact(BuildContext context, double width) =>
      width < MediaQuery.textScalerOf(context).scale(600);

  @override
  State<PlayerItemPanel> createState() => _PlayerItemPanelState();
}

class _PlayerItemPanelState extends State<PlayerItemPanel> {
  static const _edge = 12.0;
  static const _shade = [Shadow(color: Color(0x99000000), blurRadius: 10)];

  late final PlayerController playerController = widget.playerController;
  late final VideoPageController videoPageController =
      widget.videoPageController;
  late final Animation<double> _visibility = CurvedAnimation(
    parent: widget.panelVisibilityController,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  PlayerPanelHold? _menuHold;

  @override
  void dispose() {
    _menuClosed();
    super.dispose();
  }

  /// The controls stay for as long as a menu is open.
  void _menuOpened() {
    if (_menuHold != null) return;
    widget.onMenuVisibilityChanged(true);
    _menuHold = widget.acquirePlayerPanelHold();
  }

  void _menuClosed() {
    final hold = _menuHold;
    if (hold == null) return;
    _menuHold = null;
    widget.onMenuVisibilityChanged(false);
    hold.release();
  }

  Future<void> _showForwardChange() async {
    final seconds = await askNumber(
      title: 'Skip length',
      message: 'How many seconds the skip button goes forward.',
      current: playerController.playback.buttonSkipTime,
    );
    if (seconds != null) playerController.setButtonForwardTime(seconds);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) => _build(
          PlayerItemPanel.isCompact(context, constraints.maxWidth),
        ),
      );

  Widget _build(bool compact) {
    // Upright, the page around the video already keeps clear of the edges.
    final beside = !compact && widget.fillsWindow;
    final home = beside ? MediaQuery.paddingOf(context).bottom : 0.0;
    Widget inset(Widget child) => SafeArea(
          top: false,
          bottom: false,
          left: beside,
          right: beside,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: _edge),
            child: child,
          ),
        );
    return Observer(
      builder: (context) {
        final locked = playerController.panel.lockPanel;
        return Stack(
          alignment: Alignment.center,
          children: [
            if (!locked) ...[
              _scrim(top: true, height: compact ? 60 : 90),
              _scrim(top: false, height: compact ? 80 : 170),
              // With a mouse they are out of the way, beside the timeline.
              if (!isDesktop)
              Positioned.fill(
                child: _Grown(
                  shown: _visibility,
                  child: _centre(compact),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _Slid(
                  shown: _visibility,
                  from: 1,
                  child: Padding(
                    padding: EdgeInsets.only(
                        bottom: compact ? 8 : home.clamp(14, 40)),
                    child: inset(_bottomBar(compact)),
                  ),
                ),
              ),
            ],
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: _Slid(
                shown: _visibility,
                from: -1,
                child: Padding(
                  padding: EdgeInsets.only(top: compact ? 8 : 14),
                  child: inset(locked ? _unlockButton() : _topBar(compact)),
                ),
              ),
            ),
            _skipButton(compact, home, inset),
            _hud(compact),
          ],
        );
      },
    );
  }

  Widget _skipButton(bool compact, double home, Widget Function(Widget) inset) =>
      ValueListenableBuilder(
        valueListenable: playerController.skipParts,
        builder: (context, parts, _) => Observer(
          builder: (context) {
            final position = playerController.playback.currentPosition;
            final panel = playerController.panel;
            final part = panel.lockPanel || panel.pane != null
                ? null
                : parts.where((part) => part.holds(position)).firstOrNull;
            // It leaves after a while, but comes back with the controls.
            final shown = part != null &&
                (panel.showVideoController ||
                    position - part.start < const Duration(seconds: 12));
            return AnimatedPositioned(
              duration: Duration(
                  milliseconds: widget.disableAnimations ? 0 : 260),
              curve: Curves.easeOutCubic,
              right: 0,
              bottom: panel.showVideoController
                  ? PlayerItemPanel.heightAtBottom(
                          compact: compact, home: home) +
                      (compact ? 12 : 46)
                  // Clear of the subtitles.
                  : compact
                      ? 44
                      : 84,
              child: inset(
                AnimatedSwitcher(
                  duration: Duration(
                      milliseconds: widget.disableAnimations ? 0 : 200),
                  child: shown
                      ? _SkipButton(
                          key: ValueKey(part),
                          label: part.kind.action,
                          compact: compact,
                          onPressed: () => widget.skipPart(part),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            );
          },
        ),
      );

  Widget _scrim({required bool top, required double height}) => Positioned(
        top: top ? 0 : null,
        bottom: top ? null : 0,
        left: 0,
        right: 0,
        height: height,
        child: IgnorePointer(
          child: FadeTransition(
            opacity: _visibility,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: top ? Alignment.topCenter : Alignment.bottomCenter,
                  end: top ? Alignment.bottomCenter : Alignment.topCenter,
                  colors: [
                    top ? const Color(0x66000000) : const Color(0x99000000),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  Widget _hud(bool compact) => Observer(
        builder: (context) {
          final panel = playerController.panel;
          final playback = playerController.playback;
          // Only what is on the glass may follow the seconds.
          final child = panel.showSeekTime
              ? HudSeek(
                  from: playback.playerPosition,
                  to: playback.currentPosition,
                  total: playback.duration,
                  direction: panel.seekDirection,
                  cancelling: panel.seekCancelPending,
                )
              : panel.showPlaySpeed
                  ? HudSpeed(playback.playerSpeed)
                  : panel.showVolume
                      ? HudLevel.volume(playback.volume / 100)
                      : panel.showBrightness
                          ? HudLevel.brightness(panel.brightness)
                          : null;
          return Positioned(
            // Clear of the buttons in the corners of a small player.
            top: compact && panel.showVideoController ? 52 : 17,
            child: PlayerHud(
              disableAnimations: widget.disableAnimations,
              child: child,
            ),
          );
        },
      );

  /// Back, play and forward.
  Widget _centre(bool compact) {
    final play = compact ? 62.0 : 88.0;
    final skip = compact ? 46.0 : 62.0;
    final gap = SizedBox(width: compact ? 28 : 52);
    void skipBy(int seconds) {
      HapticFeedback.lightImpact();
      playerController.seekBy(Duration(seconds: seconds));
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        PlayerCircle(
          label: 'Back 10 seconds',
          size: skip,
          onPressed: () => skipBy(-10),
          child: SFIcon(SF.back10, color: Colors.white, size: skip * 0.54),
        ),
        gap,
        Observer(
          builder: (context) {
            final playback = playerController.playback;
            final playing = playback.playing;
            return PlayerCircle(
              label: playing ? 'Pause' : 'Play',
              size: play,
              onPressed: () {
                HapticFeedback.lightImpact();
                playerController.playOrPause();
              },
              child: playback.isBuffering || videoPageController.loading
                  ? SizedBox.square(
                      dimension: play * 0.4,
                      child: const LoadingIndicator(color: Colors.white),
                    )
                  : PlayPauseIcon(
                      iconColor: Colors.white,
                      iconSize: play * 0.52,
                      playing: playing,
                    ),
            );
          },
        ),
        gap,
        PlayerCircle(
          label: 'Forward 10 seconds',
          size: skip,
          onPressed: () => skipBy(10),
          child: SFIcon(SF.forward10, color: Colors.white, size: skip * 0.54),
        ),
      ],
    );
  }

  Widget _action(
    IconData icon,
    String label,
    VoidCallback? onPressed, {
    double width = 46,
  }) =>
      PlayerAction(
        label: label,
        width: width,
        onPressed: onPressed,
        child: SFIcon(icon, size: 22, color: Colors.white),
      );

  Widget _topBar(bool compact) {
    final size = compact ? 40.0 : 46.0;
    final width = compact ? 42.0 : 46.0;
    final seconds = playerController.playback.buttonSkipTime;
    return Row(
      children: [
        PlayerCircle(
          label: 'Back',
          size: size,
          onPressed: widget.onBackPressed,
          child: const SFIcon(SF.back, color: Colors.white, size: 22),
        ),
        if (!compact) ...[
          const SizedBox(width: 10),
          PlayerCapsule(
            height: size,
            children: [
              _action(SF.camera, 'Screenshot', widget.handleScreenShot),
              // Nobody touches a computer by accident.
              if (!isDesktop)
              _action(
                SF.unlock,
                'Lock controls',
                () => playerController.panel.lockPanel = true,
              ),
            ],
          ),
        ],
        const Spacer(),
        PlayerCapsule(
          height: size,
          children: [
            PlayerAction(
              label: 'Skip $seconds seconds. Hold to change',
              width: width,
              onPressed: widget.skipOP,
              onLongPress: _showForwardChange,
              child: Image.asset(
                'assets/images/forward_80.png',
                color: Colors.white,
                height: 24,
              ),
            ),
            if (!isDesktop && PhonePip.instance.isSupported.value)
              _action(
                SF.pip,
                'Picture in picture',
                widget.handleSmallWindow,
                width: width,
              ),
            CollectButton.custom(
              bangumiItem: videoPageController.bangumiItem,
              onOpen: _menuOpened,
              onClose: _menuClosed,
              builder: (context, type, toggle) => _action(
                type.icon,
                'Library: ${type.label}',
                toggle,
                width: width,
              ),
            ),
            _action(
              SF.more,
              'More options',
              () => widget.openPane(PlayerPane.options),
              width: width,
            ),
          ],
        ),
      ],
    );
  }

  /// Exactly where the lock was, so that the same tap undoes it.
  Widget _unlockButton() => Row(
        children: [
          const SizedBox(width: 46 + 10 + 4 + 46),
          PlayerCircle(
            label: 'Unlock controls',
            size: 46,
            onPressed: () => playerController.panel.lockPanel = false,
            child: const SFIcon(SF.lock, color: Colors.white, size: 22),
          ),
        ],
      );

  Widget _bottomBar(bool compact) {
    final timeline = PlayerSurface(
      // The seconds only redraw the timeline.
      child: Observer(
        builder: (context) => PlayerProgressBar(
          height: compact ? 34 : 38,
          progress: playerController.playback.currentPosition,
          buffered: playerController.playback.buffer,
          total: playerController.playback.duration,
          onDragStart: widget.handleProgressBarDragStart,
          onDragUpdate: (position) =>
              playerController.seeking.updateInteractiveSeek(position),
          onDragEnd: widget.handleProgressBarDragEnd,
          onSeek: playerController.seek,
        ),
      ),
    );
    if (compact) {
      return Row(
        children: [
          Expanded(child: timeline),
          const SizedBox(width: 8),
          PlayerCircle(
            label: videoPageController.isFullscreen
                ? 'Exit full screen'
                : 'Full screen',
            size: 34,
            onPressed: widget.handleFullscreen,
            child: SFIcon(
              videoPageController.isFullscreen
                  ? SF.fullscreenExit
                  : SF.fullscreen,
              color: Colors.white,
              size: 18,
            ),
          ),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Observer(
                builder: (context) =>
                    playerController.syncplay.syncplayRoom.isEmpty
                        ? _title()
                        : _roomChat(),
              ),
            ),
            const SizedBox(width: 16),
            if (isDesktop) ...[
              _Volume(playerController),
              const SizedBox(width: 10),
            ],
            PlayerCapsule(
              height: 46,
              children: [
                _action(
                  SF.sparkles,
                  'Upscaling',
                  () => widget.openPane(PlayerPane.upscaling),
                ),
                if (Coloured.supported)
                  _action(
                    SF.palette,
                    'Colour',
                    () => widget.openPane(PlayerPane.colour),
                  ),
                Observer(builder: (context) => _speedButton()),
                _action(
                  SF.captions,
                  'Audio and subtitles',
                  () => widget.openPane(PlayerPane.tracks),
                ),
                ListenableBuilder(
                  listenable: playerController.playback.bars,
                  builder: (context, _) => Observer(
                    builder: (context) => GlassMenu(
                      onOpen: _menuOpened,
                      onClose: _menuClosed,
                      entries: aspectRatioEntries(playerController),
                      builder: (context, toggle) =>
                          _action(SF.aspect, 'Aspect ratio', toggle),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 10),
            PlayerCapsule(
              height: 46,
              children: [
                _action(
                  SF.playlist,
                  'Episodes',
                  () => widget.openPane(PlayerPane.episodes),
                ),
                _action(SF.next, 'Next episode', widget.onNextEpisode),
                if (isDesktop)
                  _action(
                    SF.pip,
                    'Picture in picture',
                    widget.handleSmallWindow,
                  ),
                if (isDesktop)
                  _action(
                    videoPageController.isFullscreen
                        ? SF.fullscreenExit
                        : SF.fullscreen,
                    videoPageController.isFullscreen
                        ? 'Exit full screen'
                        : 'Full screen',
                    widget.handleFullscreen,
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (isDesktop)
          Row(
            children: [
              _playButtons(),
              const SizedBox(width: 10),
              Expanded(child: timeline),
            ],
          )
        else
          timeline,
      ],
    );
  }

  /// What [_centre] has, for a mouse.
  Widget _playButtons() {
    final seconds = playerController.playback.arrowKeySkipTime;
    void skipBy(int seconds) =>
        playerController.seekBy(Duration(seconds: seconds));
    return PlayerCapsule(
      height: 38,
      children: [
        Observer(builder: (context) {
          final playing = playerController.playback.playing;
          return PlayerAction(
            label: playing ? 'Pause' : 'Play',
            onPressed: playerController.playOrPause,
            child: PlayPauseIcon(
                iconColor: Colors.white, iconSize: 24, playing: playing),
          );
        }),
        _action(SF.back10, 'Back $seconds seconds', () => skipBy(-seconds),
            width: 40),
        _action(SF.forward10, 'Forward $seconds seconds',
            () => skipBy(seconds),
            width: 40),
      ],
    );
  }

  Widget _speedButton() {
    final speed = playerController.playback.playerSpeed;
    void open() => widget.openPane(PlayerPane.speed);
    if (speed == 1) return _action(SF.speed, 'Speed', open);
    return PlayerAction(
      label: 'Speed, ${speedLabel(speed)}',
      width: 56,
      onPressed: open,
      child: Text(
        speedLabel(speed),
        style: Theme.of(context)
            .textTheme
            .titleMedium
            ?.copyWith(color: Colors.white),
      ),
    );
  }

  Widget _title() {
    final text = Theme.of(context).textTheme;
    final episode = videoPageController.selectedEpisode;
    return Padding(
      padding: const EdgeInsets.only(left: 6, bottom: 1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            episodeTitle(episode, videoPageController.nameOf(episode)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.titleSmall
                ?.copyWith(color: const Color(0xB3FFFFFF), shadows: _shade),
          ),
          Text(
            videoPageController.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                text.headlineSmall?.copyWith(color: Colors.white, shadows: _shade),
          ),
        ],
      ),
    );
  }

  /// Takes the place of the title in a Watch Together room.
  Widget _roomChat() => Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: PlayerPanelHoldFocusRegion(
            acquirePlayerPanelHold: widget.acquirePlayerPanelHold,
            child: SyncPlayChatField(
              onVideo: true,
              onSend: playerController.sendSyncPlayChatMessage,
              onDone: widget.keyboardFocus.requestFocus,
            ),
          ),
        ),
      );
}

/// How loud the player is, on a computer.
class _Volume extends StatelessWidget {
  const _Volume(this.playerController);

  final PlayerController playerController;

  @override
  Widget build(BuildContext context) => PlayerCapsule(
        height: 46,
        children: [
          Observer(builder: (context) {
            final volume = playerController.playback.volume.clamp(0.0, 100.0);
            return Row(
              children: [
                PlayerAction(
                  label: volume > 0 ? 'Mute' : 'Sound on',
                  onPressed: playerController.toggleMute,
                  child: SFIcon(
                    volume <= 0
                        ? SF.volumeOff
                        : volume < 45
                            ? SF.volumeLow
                            : SF.volumeHigh,
                    size: 20,
                    color: Colors.white,
                  ),
                ),
                SizedBox(
                  width: 92,
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 4,
                      activeTrackColor: Colors.white,
                      inactiveTrackColor: const Color(0x40FFFFFF),
                      thumbShape:
                          const RoundSliderThumbShape(enabledThumbRadius: 6),
                    ),
                    child: ExcludeFocus(
                      child: Slider(
                        max: 100,
                        value: volume,
                        semanticFormatterCallback: (value) =>
                            '${value.round()}%',
                        onChanged: playerController.setVolume,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
            );
          }),
        ],
      );
}

/// The ways a video can fill the screen, for a menu.
List<GlassMenuEntry> aspectRatioEntries(PlayerController playerController) => [
      for (final ratio in PlayerAspectRatio.values)
        GlassMenuEntry(
          label: ratio.label,
          symbol: ratio.symbol,
          selected: ratio == playerController.panel.aspectRatioMode,
          onPressed: () => playerController.panel.aspectRatioMode = ratio,
        ),
      if (playerController.playback.superResolutionMode ==
              SuperResolutionMode.ultra &&
          playerController.playback.canHaveBars) ...[
        const GlassMenuEntry.divider(),
        GlassMenuEntry(
          label: 'Cinema bars',
          symbol: 'rectangle.arrowtriangle.2.inward',
          selected: playerController.playback.bars.value > 0,
          onPressed: () => playerController.playback
              .setCinemaBars(playerController.playback.bars.value == 0),
        ),
      ],
    ];

/// "Skip opening", in white so that it is seen without the controls.
class _SkipButton extends StatelessWidget {
  const _SkipButton({
    super.key,
    required this.label,
    required this.compact,
    required this.onPressed,
  });

  final String label;
  final bool compact;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => PressDim(
        label: label,
        onPressed: onPressed,
        child: Container(
          constraints: BoxConstraints(minHeight: compact ? 34 : 44),
          padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 18),
          decoration: const ShapeDecoration(
            color: Color(0xF2FFFFFF),
            shape: StadiumBorder(),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Text(
                label,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: Colors.black, fontSize: compact ? 13 : 15),
              ),
              SFIcon(SF.next, size: compact ? 14 : 16, color: Colors.black),
            ],
          ),
        ),
      );
}

/// Fades a bar in as it comes a little way from the edge of the picture. One
/// that is away leaves nothing for the phone to draw.
class _Slid extends StatelessWidget {
  const _Slid({required this.shown, required this.from, required this.child});

  final Animation<double> shown;

  /// 1 for a bar that comes from below, -1 from above.
  final double from;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: shown,
        builder: (context, child) => Offstage(
          offstage: shown.isDismissed,
          child: Opacity(
            opacity: shown.value,
            child: Transform.translate(
              offset: Offset(0, from * 18 * (1 - shown.value)),
              child: child,
            ),
          ),
        ),
        child: child,
      );
}

/// Fades the buttons in the middle in as they grow a little.
class _Grown extends StatelessWidget {
  const _Grown({required this.shown, required this.child});

  final Animation<double> shown;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: shown,
        builder: (context, child) => Offstage(
          offstage: shown.isDismissed,
          child: Opacity(
            opacity: shown.value,
            child: Transform.scale(
              scale: 0.84 + 0.16 * shown.value,
              child: child,
            ),
          ),
        ),
        child: child,
      );
}
