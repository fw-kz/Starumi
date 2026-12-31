import 'dart:async';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/pages/video/episode_labels.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/pages/videos/playable_episode.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';
import 'package:kazumi/pages/history/history_controller.dart';
import 'package:kazumi/pages/player/player_controller.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:mobx/mobx.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/modules/module_client.dart' show ModuleStream;
import 'package:kazumi/services/modules/module_failure.dart';
import 'package:kazumi/modules/bangumi/episode_item.dart';
import 'package:kazumi/modules/comments/comment_item.dart';
import 'package:kazumi/modules/comments/comment_response.dart';
import 'package:kazumi/request/apis/bangumi_api.dart';
import 'package:kazumi/services/show_details_service.dart' as shows;
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/async_session.dart';
import 'package:kazumi/services/platform/display_mode_service.dart';
import 'package:kazumi/pages/video/video_fullscreen_controller.dart';

part 'video_controller.g.dart';

class VideoPageController = _VideoPageController with _$VideoPageController;

/// Plays the videos of one show. Episodes go by their numbers, and only those
/// with a video count.
abstract class _VideoPageController with Store implements Disposable {
  _VideoPageController(
      this.historyController, this.videosController, this.modulesController);

  final HistoryController historyController;
  final VideosController videosController;
  final ModulesController modulesController;

  late BangumiItem bangumiItem;
  EpisodeInfo episodeInfo = EpisodeInfo.fromTemplate();

  @observable
  var episodeCommentsList = ObservableList<EpisodeCommentItem>();

  // [_beginEpisodeSwitch] enters the loading state; [_finishLoading] and
  // [_failLoading] are the only ways out of it. [_errorMessage] is non-null
  // only in the failed state.
  @readonly
  bool _loading = true;

  @readonly
  String? _errorMessage;

  /// The episode that was asked for.
  @observable
  int selectedEpisode = 1;

  /// The one whose video is open.
  @observable
  int? playingEpisode;

  @observable
  int commentsEpisode = 1;

  int get playbackEpisode => playingEpisode ?? selectedEpisode;

  /// What a module has found for the episode. Null for a video of one's own.
  @readonly
  ModuleVideo? _moduleVideo;

  /// Those of the episode that couldn't be opened.
  final _broken = <Uri>{};

  final fullscreen = VideoFullscreenController(
    applyFullscreen: DisplayModeService.applyVideoFullscreen,
  );

  bool get isFullscreen => fullscreen.isFullscreen;

  @observable
  bool isCommentsAscending = false;

  // Playback and comment loading have separate owners, so comment refreshes
  // never cancel playback.
  final AsyncSessionOwner _playbackSessions = AsyncSessionOwner();
  final AsyncSessionOwner _commentSessions = AsyncSessionOwner();

  String get title => bangumiItem.title;

  @readonly
  Map<int, String> _names = const {};

  /// What is known about the episodes, by their number.
  Map<int, shows.EpisodeInfo> get details => _details;
  // Changes together with the names, which tell those who show it.
  Map<int, shows.EpisodeInfo> _details = const {};

  /// Applies the route arguments exactly once, from [VideoPage.initState].
  @action
  void applyPlaybackArgs(VideoPlaybackArgs args) {
    bangumiItem = args.show;
    selectedEpisode = args.episode;
    playingEpisode = null;
    commentsEpisode = args.episode;
    unawaited(_loadNames());
  }

  Future<void> _loadNames() async {
    final known = await shows.ShowDetailsService.episodes(bangumiItem.id);
    runInAction(() {
      _details = {for (final episode in known) episode.number: episode};
      _names = {
        for (final episode in known) episode.number: ?episode.title,
      };
    });
  }

  /// What can be played, in the order of the episodes.
  @computed
  List<PlayableEpisode> get episodes => playableEpisodes(
        bangumiItem.id,
        videos: videosController,
        modules: modulesController,
      );

  bool canPlay(int episode) =>
      episodes.any((other) => other.number == episode);

  /// What [episode] is called. Empty when nobody has named it.
  String nameOf(int episode) {
    final name = _names[episode];
    if (name != null) return name;
    final show = bangumiItem.id;
    return properEpisodeName(
      episode,
      videosController.videoOf(show, episode)?.episode.episodeName ??
          modulesController.sourceOf(show)?.listing.episodes[episode]?.title ??
          '',
    );
  }

  /// How far [episode] was watched.
  Duration watchedOf(int episode) =>
      historyController.findProgress(bangumiItem.id, episode)?.progress ??
      Duration.zero;

  int? episodeAfter(int episode) => episodes
      .map((other) => other.number)
      .where((number) => number > episode)
      .firstOrNull;

  int? episodeBefore(int episode) => episodes
      .map((other) => other.number)
      .where((number) => number < episode)
      .lastOrNull;

  /// Where [episode] was left, in seconds.
  int _offsetOf(int episode) {
    if (!GStorage.getSetting(SettingsKeys.playResume)) return 0;
    return historyController
            .findProgress(bangumiItem.id, episode)
            ?.progress
            .inSeconds ??
        0;
  }

  /// Remembers how far the video of [playingEpisode] was watched.
  void rememberProgress(Duration position, {required Duration of}) {
    final episode = playingEpisode;
    // It is at the start for a moment before it goes on from where it was left.
    if (_loading || episode == null || position <= Duration.zero) return;
    unawaited(historyController.updateHistory(
      show: bangumiItem,
      episode: episode,
      episodeName: nameOf(episode),
      progress: position,
      duration: of,
    ));
  }

  /// Resets pre-switch state as a single transaction so observers see one
  /// notification instead of one per field.
  @action
  void _beginEpisodeSwitch(int episode) {
    selectedEpisode = episode;
    playingEpisode = null;
    // The comments sheet only re-queries when [commentsEpisode] changes, so
    // resetting comment state here without changing it would blank the sheet
    // permanently.
    if (episode != commentsEpisode) {
      commentsEpisode = episode;
      _resetEpisodeComments();
    }
    _loading = true;
    _errorMessage = null;
    _moduleVideo = null;
  }

  @action
  void _finishLoading() {
    _loading = false;
  }

  @action
  void _failLoading(String message) {
    _loading = false;
    _errorMessage = message;
  }

  /// Links of one's own that turned out not to be a video, until the app is
  /// closed.
  static final _notVideos = <String>{};

  /// The address of the episode's own link, while that plays.
  String? _ownLink;

  /// Asks the modules for the episode when its own link couldn't be opened.
  /// False when it had none, or there are no modules.
  bool skipBrokenLink({required PlayerController playerController}) {
    final link = _ownLink;
    if (link == null || !modulesController.canPlay || !_notVideos.add(link)) {
      return false;
    }
    playerController.playback.failure = null;
    unawaited(
        changeEpisode(selectedEpisode, playerController: playerController));
    return true;
  }

  Future<void> changeEpisode(
    int episode, {
    required PlayerController playerController,
  }) async {
    final session = _playbackSessions.begin();
    _beginEpisodeSwitch(episode);
    _broken.clear();
    await playerController.stop();
    if (session.isStale) {
      return;
    }

    final video = videosController.videoOf(bangumiItem.id, episode);
    final PlaybackInitParams playback;
    _ownLink = null;
    final source = video != null && videosController.canPlay(video)
        ? videosController.playable(video)
        : null;
    if (video != null &&
        videosController.canPlay(video) &&
        !(modulesController.canPlay &&
            _notVideos.contains('${source?.address}'))) {
      if (source == null) {
        _failLoading('The file is gone. Add it again');
        return;
      }
      if (!source.isFile) _ownLink = '${source.address}';
      KazumiLogger().i('VideoPageController: changed to episode $episode: '
          '${source.address}');
      playback = _playbackOf(
        episode,
        address: source.address,
        isFile: source.isFile,
        subtitleFolder: source.subtitleFolder,
      );
    } else if (modulesController.canPlay) {
      try {
        final found = await modulesController.play(bangumiItem, episode);
        if (session.isStale) return;
        KazumiLogger().i('VideoPageController: changed to episode $episode, '
            'from ${found.stream.address.host}');
        runInAction(() => _moduleVideo = found);
        playback = _streamOf(episode, found.stream);
      } on ModuleFailure catch (failure) {
        if (session.isActive) _failLoading(failure.message);
        return;
      }
    } else {
      _failLoading('Episode $episode has no video yet');
      return;
    }
    await _open(playback, session, playerController);
  }

  /// Goes on with another [stream] of the same episode, and uses the ones like
  /// it from now on.
  Future<void> changeStream(
    ModuleStream stream, {
    required PlayerController playerController,
  }) async {
    final found = _moduleVideo;
    if (found == null) return;
    unawaited(modulesController.prefer(found.module, stream));
    await _switchStream(found, stream, playerController);
  }

  /// Goes on with the next stream of the episode after one that couldn't be
  /// opened, and returns it. Null when none is left.
  ModuleStream? skipBrokenStream({required PlayerController playerController}) {
    final found = _moduleVideo;
    if (found == null) return null;
    _broken.add(found.stream.address);
    final next = found.streams
        .where((stream) => !_broken.contains(stream.address))
        .firstOrNull;
    if (next == null) return null;
    playerController.playback.failure = null;
    unawaited(_switchStream(found, next, playerController));
    return next;
  }

  Future<void> _switchStream(
    ModuleVideo found,
    ModuleStream stream,
    PlayerController playerController,
  ) async {
    final playback = playerController.playback;
    final position = playback.playerPosition.inSeconds;
    // One that couldn't be opened never got to where it should have begun.
    final offset = position > 0 ? position : playback.startOffset;
    final episode = selectedEpisode;
    final session = _playbackSessions.begin();
    runInAction(() {
      _beginEpisodeSwitch(episode);
      _moduleVideo = ModuleVideo(found.module, found.streams, stream);
    });
    KazumiLogger().i('VideoPageController: changed to another stream, '
        'from ${stream.address.host}');
    await playerController.stop();
    if (session.isStale) return;
    await _open(_streamOf(episode, stream, offset: offset), session,
        playerController);
  }

  Future<void> _open(
    PlaybackInitParams playback,
    AsyncSession session,
    PlayerController playerController,
  ) async {
    _finishLoading();
    final initialized = await playerController.init(playback);
    if (session.isActive && initialized) {
      playingEpisode = playback.episode;
    } else if (session.isActive) {
      _playbackSessions.cancel();
    }
  }

  PlaybackInitParams _streamOf(int episode, ModuleStream stream,
          {int? offset}) =>
      _playbackOf(
        episode,
        address: '${stream.address}',
        stream: stream,
        offset: offset,
      );

  PlaybackInitParams _playbackOf(
    int episode, {
    required String address,
    bool isFile = false,
    String? subtitleFolder,
    ModuleStream? stream,
    int? offset,
  }) =>
      PlaybackInitParams(
        videoUrl: address,
        isLocalPlayback: isFile,
        isPrivate: stream != null,
        headers: stream?.headers ?? const {},
        subtitles: stream?.subtitles ?? const [],
        subtitleFolder: subtitleFolder,
        offset: offset ?? _offsetOf(episode),
        bangumiId: bangumiItem.id,
        bangumiName: title,
        episode: episode,
        episodeTitle: episodeTitle(episode, nameOf(episode)),
        coverUrl: bangumiItem.images['large'],
      );

  void _resetEpisodeComments() {
    _commentSessions.cancel();
    episodeInfo.reset();
    episodeCommentsList.clear();
  }

  Future<bool> queryBangumiEpisodeCommentsByID(int id, int episode) async {
    final session = _commentSessions.begin();
    final EpisodeInfo latestEpisodeInfo;
    try {
      latestEpisodeInfo = await BangumiApi.getBangumiEpisodeByID(id, episode);
    } catch (_) {
      if (session.isStale) {
        return false;
      }
      rethrow;
    }
    if (session.isStale) {
      return false;
    }
    final EpisodeCommentResponse value;
    try {
      value =
          await BangumiApi.getBangumiCommentsByEpisodeID(latestEpisodeInfo.id);
    } catch (_) {
      if (session.isStale) {
        return false;
      }
      rethrow;
    }
    if (session.isStale) {
      return false;
    }
    final commentsList = value.commentList;
    if (!isCommentsAscending) {
      commentsList
          .sort((a, b) => b.comment.createdAt.compareTo(a.comment.createdAt));
    } else {
      commentsList
          .sort((a, b) => a.comment.createdAt.compareTo(b.comment.createdAt));
    }
    _applyEpisodeComments(episode, latestEpisodeInfo, commentsList);
    KazumiLogger().i(
        'VideoPageController: loaded comments list length ${episodeCommentsList.length}');
    return true;
  }

  @action
  void _applyEpisodeComments(
    int episode,
    EpisodeInfo info,
    List<EpisodeCommentItem> comments,
  ) {
    commentsEpisode = episode;
    episodeInfo = info;
    episodeCommentsList = ObservableList.of(comments);
  }

  @action
  void toggleSortOrder() {
    isCommentsAscending = !isCommentsAscending;
    episodeCommentsList.sort(
      (a, b) => isCommentsAscending
          ? a.comment.createdAt.compareTo(b.comment.createdAt)
          : b.comment.createdAt.compareTo(a.comment.createdAt),
    );
  }

  /// Called by Modular when the '/video' route scope is disposed.
  @override
  void dispose() {
    unawaited(fullscreen.close());
    _playbackSessions.cancel();
    _commentSessions.cancel();
  }
}
