import 'package:kazumi/services/modules/module_models.dart'
    show ModuleSubtitleTrack;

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
    this.headers = const {},
    this.subtitles = const [],
    this.isPrivate = false,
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

  /// What the server of a link wants to see with each request.
  final Map<String, String> headers;

  /// Those that a server has beside the video.
  final List<ModuleSubtitleTrack> subtitles;

  /// Whether the address is only meant for this phone. Such a one may have a
  /// token in it, so it is neither shown nor logged nor handed on.
  final bool isPrivate;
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

/// What may be seen of [text], something the player says about a private video.
/// Of addresses that is only the server, and nothing at all of what is sent to
/// it.
String? withoutAddresses(String text) => _sent.hasMatch(text)
    ? null
    : text.replaceAllMapped(_address,
        (match) => Uri.tryParse(match[0]!)?.host ?? '');

final _sent = RegExp('http-?header|authorization|cookie|token',
    caseSensitive: false);
final _address = RegExp(r'''https?://[^\s'"\]),]+''');
