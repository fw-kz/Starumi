import 'package:hive_ce/hive.dart';

part 'download_module.g.dart';

/// The videos of one show.
///
/// Downloads were the only videos the app kept until 0.8.1, hence the names
/// here. A record from then carries the name of the source it came from, and
/// what it holds still plays.
@HiveType(typeId: 7)
class DownloadRecord {
  /// The [pluginName] of videos that people added themselves.
  static const own = 'own';

  @HiveField(0)
  int bangumiId;

  @HiveField(1)
  String bangumiName;

  @HiveField(2)
  String bangumiCover;

  @HiveField(3)
  String pluginName;

  @HiveField(4)
  Map<int, DownloadEpisode> episodes;

  @HiveField(5)
  DateTime createdAt;

  String get key => '${pluginName}_$bangumiId';

  static String ownKey(int bangumiId) => '${own}_$bangumiId';

  bool get isOwn => pluginName == own;

  DownloadRecord(
    this.bangumiId,
    this.bangumiName,
    this.bangumiCover,
    this.pluginName,
    this.episodes,
    this.createdAt,
  );
}

/// The video of one episode: a file in the app, a link, or both.
@HiveType(typeId: 8)
class DownloadEpisode {
  @HiveField(0)
  int episodeNumber;

  @HiveField(1)
  String episodeName;

  @HiveField(2)
  int road;

  /// One of [DownloadStatus].
  @HiveField(3)
  int status;

  @HiveField(4)
  double progressPercent;

  @HiveField(5)
  int totalSegments;

  @HiveField(6)
  int downloadedSegments;

  /// The file to play. A playlist only for a stream that was downloaded.
  @HiveField(7)
  String localM3u8Path;

  @HiveField(8)
  String downloadDirectory;

  /// The address of a link.
  @HiveField(9)
  String networkM3u8Url;

  @HiveField(10)
  DateTime? completedAt;

  @HiveField(11, defaultValue: '')
  String errorMessage;

  @HiveField(12, defaultValue: 0)
  int totalBytes;

  @HiveField(13, defaultValue: '')
  String episodePageUrl;

  DownloadEpisode(
    this.episodeNumber,
    this.episodeName,
    this.road,
    this.status,
    this.progressPercent,
    this.totalSegments,
    this.downloadedSegments,
    this.localM3u8Path,
    this.downloadDirectory,
    this.networkM3u8Url,
    this.completedAt,
    this.errorMessage,
    this.totalBytes,
    this.episodePageUrl,
  );
}

class DownloadStatus {
  static const int pending = 0;

  /// Only in records from before 0.8.1.
  static const int resolving = 1;
  static const int downloading = 2;

  /// The file is in the app.
  static const int completed = 3;
  static const int failed = 4;
  static const int paused = 5;

  /// A link that nobody asked to download.
  static const int linked = 6;

  static bool isRunning(int status) =>
      status == pending || status == resolving || status == downloading;
}
