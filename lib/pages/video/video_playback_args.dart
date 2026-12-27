import 'package:kazumi/modules/bangumi/bangumi_item.dart';

/// Route arguments for '/video/'. Entry points hand playback context over
/// through the route instead of pre-filling a shared controller, which lets
/// [VideoPageController] live and die with the route.
class VideoPlaybackArgs {
  const VideoPlaybackArgs({required this.show, required this.episode});

  final BangumiItem show;

  /// One that has a video.
  final int episode;
}
