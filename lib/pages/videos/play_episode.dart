import 'package:flutter/widgets.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/pages/history/history_controller.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/pages/videos/add_videos_sheet.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';

/// The episode Play opens: the one a show was left at, or the next one with a
/// video if that is watched to the end or has none. Null for a show that is new.
int? episodeToPlay(History? history, Iterable<int> playable) {
  if (history == null) return playable.firstOrNull;
  final last = history.lastWatchEpisode;
  if (!isWatched(history, last) && playable.contains(last)) return last;
  return playable.where((episode) => episode > last).firstOrNull ?? last;
}

/// Whether [episode] was watched to the end. It then starts over next time.
bool isWatched(History history, int episode) =>
    history.progresses[episode]?.progress == Duration.zero;

/// Plays an episode of [show], or goes on where it was left. An episode without
/// a video gets one first.
Future<void> playEpisode(
  BuildContext context,
  BangumiItem show, {
  int? episode,
}) async {
  final videos = inject<VideosController>();
  final playable = videos.playableOf(show.id);
  final wanted = episode ??
      episodeToPlay(
          inject<HistoryController>().historyOf(show.id), playable);
  var ready = playable.contains(wanted) ? wanted : null;
  if (ready == null) {
    final added = await showAddVideos(context,
        show: show, videos: videos, episode: wanted);
    if (added.isEmpty || !context.mounted) return;
    ready = added.contains(wanted) ? wanted : added.first;
  }
  await context.pushNamed('/video/',
      arguments: VideoPlaybackArgs(show: show, episode: ready!));
}

/// Adds videos to [show] and says so.
Future<List<int>> addVideos(
  BuildContext context,
  BangumiItem show, {
  int? episode,
}) async {
  final added = await showAddVideos(context,
      show: show, videos: inject<VideosController>(), episode: episode);
  if (added.isNotEmpty) {
    KazumiDialog.showToast(
      message: added.length == 1
          ? 'Added episode ${added.single}'
          : 'Added ${added.length} videos',
    );
  }
  return added;
}
