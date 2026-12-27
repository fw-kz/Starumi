import 'dart:async';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/pages/video/episode_labels.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';
import 'package:kazumi/pages/history/history_controller.dart';
import 'package:kazumi/pages/player/player_controller.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:mobx/mobx.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/modules/bangumi/episode_item.dart';
import 'package:kazumi/modules/comments/comment_item.dart';
import 'package:kazumi/modules/comments/comment_response.dart';
import 'package:kazumi/request/apis/bangumi_api.dart';
import 'package:kazumi/services/show_details_service.dart'
    show ShowDetailsService;
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/async_session.dart';
import 'package:kazumi/services/platform/display_mode_service.dart';
import 'package:kazumi/pages/video/video_fullscreen_controller.dart';

part 'video_controller.g.dart';

class VideoPageController = _VideoPageController with _$VideoPageController;

/// Plays the videos of one show. Episodes go by their numbers, and only those
/// with a video count.
abstract class _VideoPageController with Store implements Disposable {
  _VideoPageController(this.historyController, this.videosController);

  final HistoryController historyController;
  final VideosController videosController;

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

  String get title =>
      bangumiItem.nameCn.isNotEmpty ? bangumiItem.nameCn : bangumiItem.name;

  @readonly
  Map<int, String> _names = const {};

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
    final names = await ShowDetailsService.names(bangumiItem.id);
    runInAction(() => _names = names);
  }

  /// What can be played, in the order of the episodes.
  @computed
  List<ShowVideo> get videos => [
        for (final video in videosController.videosOf(bangumiItem.id))
          if (videosController.canPlay(video)) video,
      ];

  /// What [episode] is called. Empty when nobody has named it.
  String nameOf(int episode) {
    final name = _names[episode];
    if (name != null) return name;
    final video = videosController.videoOf(bangumiItem.id, episode);
    return properEpisodeName(episode, video?.episode.episodeName ?? '');
  }

  int? episodeAfter(int episode) {
    for (final video in videos) {
      if (video.number > episode) return video.number;
    }
    return null;
  }

  int? episodeBefore(int episode) {
    for (final video in videos.reversed) {
      if (video.number < episode) return video.number;
    }
    return null;
  }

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

  Future<void> changeEpisode(
    int episode, {
    required PlayerController playerController,
  }) async {
    final session = _playbackSessions.begin();
    _beginEpisodeSwitch(episode);
    await playerController.stop();
    if (session.isStale) {
      return;
    }

    final video = videosController.videoOf(bangumiItem.id, episode);
    if (video == null || !videosController.canPlay(video)) {
      _failLoading('Episode $episode has no video yet');
      return;
    }
    final source = videosController.playable(video);
    if (source == null) {
      _failLoading('The file is gone. Add it again');
      return;
    }
    _finishLoading();
    KazumiLogger().i(
        'VideoPageController: changed to episode $episode: ${source.address}');

    final initialized = await playerController.init(PlaybackInitParams(
      videoUrl: source.address,
      isLocalPlayback: source.isFile,
      offset: _offsetOf(episode),
      subtitleFolder: source.subtitleFolder,
      bangumiId: bangumiItem.id,
      bangumiName: title,
      episode: episode,
      episodeTitle: episodeTitle(episode, nameOf(episode)),
      coverUrl: bangumiItem.images['large'],
    ));
    if (session.isActive && initialized) {
      playingEpisode = episode;
    } else if (session.isActive) {
      _playbackSessions.cancel();
    }
  }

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
