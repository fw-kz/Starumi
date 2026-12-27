import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/modules/history/history_module.dart';

final class WatchStats {
  const WatchStats({
    this.watchedEpisodeCount = 0,
    this.watchedBangumiCount = 0,
    this.videoCount = 0,
  });

  final int watchedEpisodeCount;
  final int watchedBangumiCount;
  final int videoCount;

  @override
  bool operator ==(Object other) =>
      other is WatchStats &&
      other.watchedEpisodeCount == watchedEpisodeCount &&
      other.watchedBangumiCount == watchedBangumiCount &&
      other.videoCount == videoCount;

  @override
  int get hashCode => Object.hash(
        watchedEpisodeCount,
        watchedBangumiCount,
        videoCount,
      );

  factory WatchStats.from({
    required List<History> histories,
    required List<DownloadRecord> downloadRecords,
  }) {
    final watchedEpisodes = <(int, int)>{};
    final watchedBangumiIds = <int>{};
    for (final history in histories) {
      if (history.progresses.isEmpty) continue;
      final bangumiId = history.bangumiItem.id;
      watchedBangumiIds.add(bangumiId);
      for (final episode in history.progresses.keys) {
        watchedEpisodes.add((bangumiId, episode));
      }
    }

    return WatchStats(
      watchedEpisodeCount: watchedEpisodes.length,
      watchedBangumiCount: watchedBangumiIds.length,
      videoCount: {
        for (final record in downloadRecords)
          for (final episode in record.episodes.keys)
            (record.bangumiId, episode),
      }.length,
    );
  }
}
