import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:mobx/mobx.dart' as mobx;
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';

import 'package:kazumi/bean/widget/desktop_frame.dart';
import 'package:kazumi/bean/widget/loading_indicator.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/widget/media_error_widget.dart';
import 'package:kazumi/navigation.dart';
import 'package:kazumi/pages/player/episode_comments_sheet.dart';
import 'package:kazumi/pages/player/pane/episodes_pane.dart';
import 'package:kazumi/pages/player/pane/options_pane.dart';
import 'package:kazumi/bean/widget/pane.dart';
import 'package:kazumi/pages/player/pane/player_pane_host.dart';
import 'package:kazumi/pages/player/pane/speed_pane.dart';
import 'package:kazumi/pages/player/pane/stream_pane.dart';
import 'package:kazumi/pages/player/pane/tracks_pane.dart';
import 'package:kazumi/pages/player/pane/colour_pane.dart';
import 'package:kazumi/pages/player/pane/upscaling_pane.dart';
import 'package:kazumi/pages/player/player_controller.dart';
import 'package:kazumi/pages/player/player_buttons.dart';
import 'package:kazumi/pages/player/player_item.dart';
import 'package:kazumi/pages/player/syncplay_sheet.dart';
import 'package:kazumi/pages/player/video_details_sheet.dart';
import 'package:kazumi/pages/video/video_controller.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/pages/video/episodes_below.dart';
import 'package:kazumi/pages/video/video_page_layout.dart';
import 'package:kazumi/pages/video/video_system_bars.dart';
import 'package:kazumi/pages/videos/play_episode.dart';
import 'package:kazumi/pages/videos/remove_video.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';
import 'package:kazumi/services/platform/app_window.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/player/remote.dart';
import 'package:kazumi/services/player/timed_shutdown_service.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/services/video_files.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/utils/platform.dart';

class VideoPage extends StatefulWidget {
  const VideoPage({
    super.key,
    required this.args,
    required this.playerController,
    required this.videoPageController,
  });

  final VideoPlaybackArgs args;
  final PlayerController playerController;
  final VideoPageController videoPageController;

  @override
  State<VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<VideoPage>
    with SingleTickerProviderStateMixin {
  PlayerController get playerController => widget.playerController;
  VideoPageController get videoPageController => widget.videoPageController;
  bool _didInitializePlayback = false;
  bool _isExiting = false;
  final FocusNode keyboardFocus =
      FocusNode(debugLabel: 'Video player shortcut scope');

  late TabController tabController;

  late final bool disableAnimations;

  late final mobx.ReactionDisposer _failureListener;

  late ModalRoute<Object?> _route;

  /// The page is open by then, and nothing on it stutters.
  static const Duration _startDelay = Duration(milliseconds: 400);

  @override
  void initState() {
    super.initState();
    videoPageController.applyPlaybackArgs(widget.args);

    tabController = TabController(length: 2, vsync: this);

    disableAnimations =
        GStorage.getSetting(SettingsKeys.playerDisableAnimations);
    _failureListener = mobx.reaction<String?>(
      (_) => playerController.playback.failure,
      _skipBrokenStream,
    );
  }

  /// A site often has the same video on several servers, and one may be down.
  void _skipBrokenStream(String? failure) {
    if (failure == null || _isExiting) return;
    final next = videoPageController.skipBrokenStream(
        playerController: playerController);
    if (next == null) {
      if (videoPageController.skipBrokenLink(
          playerController: playerController)) {
        KazumiDialog.showToast(
            message: 'The link saved for this episode isn\'t a video. '
                'Asking your modules');
        return;
      }
      // The small window has no room to say why.
      if (isDesktop) unawaited(AppWindow.instance.setSmall(false));
      return;
    }
    final name = videoPageController.moduleVideo!.nameOf(next);
    KazumiDialog.showToast(message: 'That stream didn\'t open. Trying $name');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didInitializePlayback) {
      return;
    }
    _didInitializePlayback = true;
    _route = ModalRoute.of(context)!;
    closeOnExternalNavigation(_route);
    videoPageController.fullscreen.attach(_route);
    unawaited(_start());
  }

  Future<void> _start() async {
    await Future<void>.delayed(_startDelay);
    await changeEpisode(videoPageController.selectedEpisode);
  }

  @override
  void dispose() {
    _failureListener();
    clearExternalNavigationMark(_route);
    if (!isDesktop) {
      try {
        ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
      } catch (_) {}
    }
    unawaited(videoPageController.fullscreen.close());
    if (isDesktop) unawaited(AppWindow.instance.setSmall(false));
    keyboardFocus.dispose();
    tabController.dispose();
    TimedShutdownService().cancel();
    super.dispose();
  }

  Future<void> changeEpisode(int episode) async {
    if (!mounted || _isExiting) {
      return;
    }
    await videoPageController.changeEpisode(episode,
        playerController: playerController);
  }

  /// On the glass over the picture, or in a sheet while the phone is upright.
  void _openPane(PlayerPane pane, {required bool overPicture}) {
    if (overPicture) {
      playerController.panel.pane = pane;
      return;
    }
    unawaited(showPaneSheet(
      context,
      _buildPane(pane, overPicture: false),
      // The picture stays as bright as it is.
      barrierColor: Colors.transparent,
    ));
  }

  Widget _buildPane(PlayerPane pane, {required bool overPicture}) =>
      switch (pane) {
        PlayerPane.upscaling =>
          UpscalingPane(playerController: playerController),
        PlayerPane.colour => ColourPane(playerController: playerController),
        PlayerPane.speed => SpeedPane(playerController: playerController),
        PlayerPane.tracks => _tracks,
        PlayerPane.episodes => _episodes,
        PlayerPane.options => OptionsPane(
            playerController: playerController,
            tracks: overPicture ? null : _tracks,
            streams: _streams,
            onVideoDetails: () => showVideoDetailsSheet(
              context,
              playerController: playerController,
            ),
            onWatchTogether: () => showSyncPlaySheet(
              context,
              playerController: playerController,
              changeEpisode: changeEpisode,
            ),
            onCast: playerController.isLocalPlayback ||
                    playerController.isPrivate
                ? null
                : _cast,
            onTimerExpired: pauseForTimedShutdown,
          ),
      };

  /// Null when there is nothing to choose from.
  StreamPane? get _streams => switch (videoPageController.moduleVideo) {
        final video? when video.streams.length > 1 => StreamPane(
            video: video,
            onChosen: (stream) {
              // It plays already, or could be tried again.
              if (stream == video.stream && _failure == null) return;
              unawaited(videoPageController.changeStream(stream,
                  playerController: playerController));
            },
          ),
        _ => null,
      };

  /// Why there is nothing to see: there is no video, or it can't be opened.
  String? get _failure =>
      videoPageController.errorMessage ?? playerController.playback.failure;

  Widget get _tracks => TracksPane(
        tracks: playerController.playback.tracks,
        onChooseFile: _chooseSubtitles,
      );

  Widget get _episodes => Observer(
        builder: (context) => EpisodesPane(
          title: videoPageController.title,
          episodes: videoPageController.episodes,
          nameOf: videoPageController.nameOf,
          playing: videoPageController.selectedEpisode,
          onSelected: (episode) {
            playerController.panel.pane = null;
            if (episode == videoPageController.selectedEpisode) return;
            unawaited(changeEpisode(episode));
          },
          onAdd: () {
            playerController.panel.pane = null;
            unawaited(_addVideos());
          },
        ),
      );

  /// Pauses the video for as long as [work] is in front of it.
  Future<T> _whilePaused<T>(Future<T> Function() work) async {
    final wasPlaying = playerController.playback.playing;
    if (wasPlaying) unawaited(playerController.pause());
    try {
      return await work();
    } finally {
      if (mounted && wasPlaying) unawaited(playerController.play());
    }
  }

  Future<void> _addVideos({int? episode}) async {
    final added = await _whilePaused(
      () => addVideos(context, videoPageController.bangumiItem,
          episode: episode),
    );
    final selected = videoPageController.selectedEpisode;
    // It can also be that a module has it now.
    final isThere = videoPageController.errorMessage != null &&
        videoPageController.canPlay(selected);
    if (added.contains(selected) || isThere) await changeEpisode(selected);
  }

  /// Without it, a module may have the episode.
  Future<void> _removeOwn(ShowVideo video) async {
    if (!await removeVideo(
        context, videoPageController.videosController, video)) {
      return;
    }
    if (!mounted) return;
    if (videoPageController.canPlay(video.number) ||
        videoPageController.modulesController.canPlay) {
      await changeEpisode(video.number);
    } else {
      await Navigator.of(context).maybePop();
    }
  }

  /// Subtitles from a file stay with the video for the next time.
  Future<void> _chooseSubtitles() async {
    final videos = videoPageController.videosController;
    final show = videoPageController.bangumiItem.id;
    final episode = videoPageController.playingEpisode;
    if (episode == null) return;
    try {
      final file = await _whilePaused(VideoFiles.pickSubtitles);
      if (file == null) return;
      final video = videos.videoOf(show, episode);
      // Those of a module can't be kept, as the video isn't here either.
      final path = video == null || !videos.canPlay(video)
          ? file.path
          : await videos.addSubtitles(video, file);
      if (videoPageController.playingEpisode != episode) return;
      await playerController.playback.tracks.addSubtitles(path);
    } on NotSubtitlesException {
      KazumiDialog.showToast(
          message: 'Choose a file that ends in .srt, .ass, .ssa or .vtt');
    } catch (e, stackTrace) {
      KazumiLogger().e('VideoPage: failed to add subtitles',
          error: e, stackTrace: stackTrace);
      KazumiDialog.showToast(message: 'Couldn\'t add the subtitles. Try again');
    }
  }

  void _cast() => unawaited(
        _whilePaused(
          () => RemotePlay().castVideo(
            playerController.videoUrl,
            title: playerController.mediaTitle,
          ),
        ),
      );

  Future<void> _onBackPressed() async {
    // On a computer Escape leaves full screen, so this button goes all the way.
    if (isDesktop && videoPageController.isFullscreen) {
      await videoPageController.fullscreen.setFullscreen(false);
      if (!mounted) return;
    }
    await Navigator.of(context).maybePop();
  }

  void pauseForTimedShutdown() {
    if (playerController.playback.playing) {
      playerController.pause();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Immersive(child: PopScope(
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) {
          setState(() => _isExiting = true);
          playerController.beginShutdown();
        }
      },
      child: Observer(builder: (context) {
        return VideoSystemBars(
          fullscreen: videoPageController.isFullscreen,
          child: Scaffold(
            body: VideoPageLayout(
              fullscreen: videoPageController.isFullscreen,
              playerBuilder: (fillsWindow) => ColoredBox(
                color: Colors.black,
                child: Focus(
                  focusNode: keyboardFocus,
                  autofocus: true,
                  // Cleanup resets loading while the route is still visible.
                  child: _isExiting
                      ? const SizedBox.expand()
                      : Observer(builder: (_) => _buildPlayerBody(fillsWindow)),
                ),
              ),
              tabs: _buildTabBody(),
              pane: PlayerPaneHost(
                panel: playerController.panel,
                disableAnimations: disableAnimations,
                builder: (pane) => _buildPane(pane, overPicture: true),
              ),
            ),
          ),
        );
      }),
    ));
  }

  Widget _buildPlayerBody(bool fillsWindow) {
    final failure = _failure;
    final episode = videoPageController.selectedEpisode;
    if (failure == null && !playerController.playback.loading) {
      return PlayerItem(
        fillsWindow: fillsWindow,
        playerController: playerController,
        videoPageController: videoPageController,
        openPane: (pane) => _openPane(pane, overPicture: fillsWindow),
        changeEpisode: changeEpisode,
        onBackPressed: _onBackPressed,
        keyboardFocus: keyboardFocus,
        disableAnimations: disableAnimations,
      );
    }
    return Stack(
      children: [
        Positioned.fill(
          child: failure == null
              ? const Center(
                  child: LoadingIndicator(color: Colors.white),
                )
              : _buildFailure(failure, episode),
        ),
        _buildLoadingButtons(fillsWindow),
      ],
    );
  }

  Widget _buildFailure(String failure, int episode) {
    final isThere = videoPageController.canPlay(episode);
    final streams = _streams;
    final own = streams == null && videoPageController.moduleVideo == null
        ? videoPageController.videosController
            .videoOf(videoPageController.bangumiItem.id, episode)
        : null;
    return MediaErrorWidget(
      title: isThere ? 'Can\'t play this video' : 'No video',
      errMsg: failure,
      icon: SF.videoOff,
      actions: [
        // Trying the same again also has a button above the picture.
        if (streams != null)
          StateActionButton(
            text: 'Try another stream',
            onPressed: () => showPaneSheet(context, streams),
          )
        else if (isThere)
          StateActionButton(
            text: 'Try again',
            onPressed: () => changeEpisode(episode),
          ),
        StateActionButton.tonal(
          text: isThere ? 'Choose another video' : 'Add a video',
          onPressed: () => _addVideos(episode: episode),
        ),
        if (own != null)
          StateActionButton.tonal(
            text: isOnlyLink(videoPageController.videosController, own)
                ? 'Remove link'
                : 'Remove video',
            onPressed: () => _removeOwn(own),
          ),
      ],
    );
  }

  /// The buttons a player that isn't there yet can't draw.
  Widget _buildLoadingButtons(bool wide) {
    final size = wide ? 46.0 : 40.0;
    Widget action(IconData icon, String label, VoidCallback onPressed) =>
        PlayerAction(
          label: label,
          width: size,
          onPressed: onPressed,
          child: SFIcon(icon, size: 22, color: Colors.white),
        );
    return Positioned(
      left: 0,
      top: wide ? 14 : 8,
      right: 0,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              PlayerCircle(
                label: 'Back',
                size: size,
                onPressed: _onBackPressed,
                child: const SFIcon(SF.back, size: 22, color: Colors.white),
              ),
              const Spacer(),
              PlayerCapsule(
                height: size,
                children: [
                  action(
                    SF.refresh,
                    'Try again',
                    () => changeEpisode(videoPageController.selectedEpisode),
                  ),
                  if (wide)
                    action(
                      SF.playlist,
                      'Episodes',
                      () => _openPane(PlayerPane.episodes, overPicture: true),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTabBody() {
    final colors = Theme.of(context).colorScheme;
    final int episodeNum = videoPageController.commentsEpisode;

    Widget body = ColoredBox(
      color: colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: TabBarView(
              physics: const NeverScrollableScrollPhysics(),
              controller: tabController,
              children: [
                Observer(
                  builder: (context) => EpisodesBelow(
                    title: videoPageController.title,
                    episodes: videoPageController.episodes,
                    nameOf: videoPageController.nameOf,
                    details: videoPageController.details,
                    watchedOf: videoPageController.watchedOf,
                    playing: videoPageController.selectedEpisode,
                    onSelected: (episode) {
                      if (episode == videoPageController.selectedEpisode) {
                        return;
                      }
                      unawaited(changeEpisode(episode));
                    },
                    onAdd: () => unawaited(_addVideos()),
                  ),
                ),
                EpisodeCommentsSheet(
                  episode: episodeNum,
                  playing: videoPageController.selectedEpisode,
                  videoPageController: videoPageController,
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (disableAnimations) {
      final child = body;
      body = Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child,
        ),
      );
    }
    return body;
  }
}
