/// What the player opens.
class PlaybackInitParams {
  const PlaybackInitParams({
    required this.videoUrl,
    required this.isLocalPlayback,
    required this.offset,
    required this.bangumiId,
    required this.bangumiName,
    required this.episode,
    required this.episodeTitle,
    this.subtitleFolder,
    this.coverUrl,
  });

  /// The path of a file, or a link.
  final String videoUrl;
  final bool isLocalPlayback;

  /// Where to start, in seconds.
  final int offset;
  final int bangumiId;
  final String bangumiName;
  final int episode;
  final String episodeTitle;

  /// Every subtitle file in here goes with the link, as do those beside a file.
  final String? subtitleFolder;
  final String? coverUrl;
}

class SyncPlayChatMessage {
  final String username;
  final String message;
  final bool fromRemote;
  final DateTime time;

  SyncPlayChatMessage({
    required this.username,
    required this.message,
    this.fromRemote = true,
    DateTime? time,
  }) : time = time ?? DateTime.now();
}

/// What can open over the picture in place of the controls.
enum PlayerPane { upscaling, speed, tracks, episodes, options }
