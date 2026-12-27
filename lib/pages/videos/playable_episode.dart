import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';

/// An episode that can be played, and where its video is.
class PlayableEpisode {
  const PlayableEpisode(this.number, {this.video, this.module});

  final int number;

  /// What people have added themselves. It goes before that of a module.
  final ShowVideo? video;

  /// What has the episode when there is no [video].
  final AddedModule? module;
}

/// What is known to be playable of a show, in the order of the episodes.
List<PlayableEpisode> playableEpisodes(
  int showId, {
  required VideosController videos,
  required ModulesController modules,
}) {
  final own = {
    for (final video in videos.videosOf(showId))
      if (videos.canPlay(video)) video.number: video,
  };
  final source = modules.sourceOf(showId);
  final numbers = {...own.keys, ...?source?.listing.episodes.keys};
  return [
    for (final number in numbers.toList()..sort())
      PlayableEpisode(
        number,
        video: own[number],
        module: own.containsKey(number) ? null : source?.module,
      ),
  ];
}
