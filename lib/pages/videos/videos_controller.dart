import 'dart:io';

import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/repositories/download_repository.dart';
import 'package:kazumi/services/download/download_manager.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/utils/file_system.dart';
import 'package:kazumi/utils/platform.dart';
import 'package:mobx/mobx.dart';
import 'package:path/path.dart' as path;

part 'videos_controller.g.dart';

/// The video of one episode, and the record that keeps it.
class ShowVideo {
  const ShowVideo(this.recordKey, this.episode);

  final String recordKey;
  final DownloadEpisode episode;

  int get number => episode.episodeNumber;
}

class VideosController = _VideosController with _$VideosController;

/// The videos people add to a show: files, which the app keeps, and links,
/// which play from where they are and can be downloaded.
abstract class _VideosController with Store {
  _VideosController(this._repository, this._manager);

  final IDownloadRepository _repository;
  final IDownloadManager _manager;

  /// Copies of what is stored, by [DownloadRecord.key]. A download changes the
  /// original many times a second.
  final records = ObservableMap<String, DownloadRecord>();

  final _speeds = <String, double>{};
  DateTime _lastProgress = DateTime(0);
  static const _progressInterval = Duration(milliseconds: 500);

  Future<void> init() async {
    // What was on its way when the app closed waits to be continued.
    for (final record in _repository.getAllRecords()) {
      final running = record.episodes.values
          .where((episode) => DownloadStatus.isRunning(episode.status))
          .toList();
      if (running.isEmpty) continue;
      for (final episode in running) {
        episode.status = DownloadStatus.paused;
      }
      await _repository.putRecord(record);
    }
    refresh();
    _manager.onProgress = _onProgress;
  }

  @action
  void refresh() {
    records
      ..clear()
      ..addAll({
        for (final record in _repository.getAllRecords())
          record.key: _copyRecord(record),
      });
  }

  @action
  void _refreshRecord(String key) {
    final record = _repository.getRecord(key);
    if (record == null || record.episodes.isEmpty) {
      records.remove(key);
    } else {
      records[key] = _copyRecord(record);
    }
  }

  void _onProgress(
      String recordKey, int number, DownloadEpisode episode, double speed) {
    if (_repository.getRecord(recordKey)?.episodes[number] == null) return;
    _repository.updateEpisode(recordKey, number, episode);

    final running = DownloadStatus.isRunning(episode.status);
    if (running) {
      _speeds[_taskKey(recordKey, number)] = speed;
    } else {
      _speeds.remove(_taskKey(recordKey, number));
    }
    final now = DateTime.now();
    if (!running || now.difference(_lastProgress) >= _progressInterval) {
      _lastProgress = now;
      _refreshRecord(recordKey);
    }
  }

  static String _taskKey(String recordKey, int number) =>
      '${recordKey}_$number';

  /// Bytes a second.
  double speedOf(ShowVideo video) =>
      _speeds[_taskKey(video.recordKey, video.number)] ?? 0;

  /// The shows that have videos, the one that got its first one last on top.
  List<BangumiItem> get shows {
    final ofShow = <int, DownloadRecord>{};
    for (final record in records.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt))) {
      ofShow.putIfAbsent(record.bangumiId, () => record);
    }
    return [
      for (final record in ofShow.values)
        BangumiItem(
          id: record.bangumiId,
          type: 2,
          name: record.bangumiName,
          nameCn: record.bangumiName,
          summary: '',
          airDate: '',
          airWeekday: 0,
          rank: 0,
          images: {'large': record.bangumiCover},
          tags: [],
          alias: [],
          ratingScore: 0,
          votes: 0,
          votesCount: [],
          info: '',
        ),
    ];
  }

  /// The videos of a show by episode, each episode once.
  ///
  /// A show can have records of downloads from before 0.8.1 as well. What was
  /// added since comes first, unless only the older one can be played.
  List<ShowVideo> videosOf(int showId) {
    final found = <int, ShowVideo>{};
    final ofShow = records.values
        .where((record) => record.bangumiId == showId)
        .toList()
      ..sort((a, b) => (a.isOwn ? 0 : 1).compareTo(b.isOwn ? 0 : 1));
    for (final record in ofShow) {
      for (final episode in record.episodes.values) {
        final video = ShowVideo(record.key, episode);
        final known = found[video.number];
        if (known == null || !canPlay(known) && canPlay(video)) {
          found[video.number] = video;
        }
      }
    }
    return found.values.toList()..sort((a, b) => a.number.compareTo(b.number));
  }

  ShowVideo? videoOf(int showId, int episode) {
    for (final video in videosOf(showId)) {
      if (video.number == episode) return video;
    }
    return null;
  }

  /// The episodes of a show that can be played, in order.
  List<int> playableOf(int showId) => [
        for (final video in videosOf(showId))
          if (canPlay(video)) video.number,
      ];

  /// Whether there is a file, or an address to play from in the meantime. The
  /// addresses in older records only worked for the source that found them.
  bool canPlay(ShowVideo video) =>
      video.episode.status == DownloadStatus.completed || isLink(video);

  bool isLink(ShowVideo video) =>
      video.episode.networkM3u8Url.isNotEmpty &&
      (records[video.recordKey]?.isOwn ?? false);

  /// What the player opens. Null when the file is gone. A file has its subtitles
  /// beside it, and a link has a folder for them.
  ({String address, bool isFile, String? subtitleFolder})? playable(
      ShowVideo video) {
    final file = _manager.getLocalVideoPath(video.episode);
    if (file == null && !isLink(video)) return null;
    final folder = video.episode.downloadDirectory;
    return (
      address: file ?? video.episode.networkM3u8Url,
      isFile: file != null,
      subtitleFolder: folder.isEmpty || file != null && path.isWithin(folder, file)
          ? null
          : folder,
    );
  }

  DownloadRecord _ownRecordOf(BangumiItem show) =>
      _repository.getRecord(DownloadRecord.ownKey(show.id)) ??
      DownloadRecord(show.id, show.title, show.images['large'] ?? '',
          DownloadRecord.own, {}, DateTime.now());

  /// Moves [file] into the app as an episode of [show], in the place of a
  /// video that was added for the episode before. On a computer it stays where
  /// it is, as it belongs to a collection there.
  Future<void> addFile(
    BangumiItem show,
    int episode,
    File file, {
    String name = '',
    List<File> subtitles = const [],
  }) async {
    final record = _ownRecordOf(show);
    await _clear(record, episode);
    final directory = await _manager.createEpisodeDirectory(record, episode);
    final video = isDesktop
        ? file
        : await moveFile(
            file,
            path.join(directory.path,
                'video${path.extension(file.path).toLowerCase()}'),
          );
    for (final subtitle in subtitles) {
      await _takeSubtitles(subtitle, video: video, into: directory);
    }
    record.episodes[episode] = DownloadEpisode(
      episode,
      name,
      0,
      DownloadStatus.completed,
      1,
      1,
      1,
      video.path,
      directory.path,
      '',
      DateTime.now(),
      '',
      await video.length(),
      '',
    );
    await _repository.putRecord(record);
    _refreshRecord(record.key);
  }

  Future<void> addLink(
    BangumiItem show,
    int episode,
    Uri address, {
    String name = '',
  }) async {
    final record = _ownRecordOf(show);
    await _clear(record, episode);
    record.episodes[episode] = DownloadEpisode(
      episode,
      name,
      0,
      DownloadStatus.linked,
      0,
      0,
      0,
      '',
      '',
      '$address',
      null,
      '',
      0,
      '',
    );
    await _repository.putRecord(record);
    _refreshRecord(record.key);
  }

  /// Moves the subtitles in [file] into the folder of [video], where the player
  /// looks for them. Returns where they are now.
  Future<String> addSubtitles(ShowVideo video, File file) async {
    final record = _repository.getRecord(video.recordKey);
    final episode = record?.episodes[video.number];
    if (record == null || episode == null) {
      throw StateError('The video was deleted in the meantime');
    }
    final directory =
        await _manager.createEpisodeDirectory(record, video.number);
    final taken = await _takeSubtitles(file,
        video: File(episode.localM3u8Path), into: directory);
    if (episode.downloadDirectory != directory.path) {
      episode.downloadDirectory = directory.path;
      await _repository.updateEpisode(record.key, video.number, episode);
      _refreshRecord(record.key);
    }
    return taken.path;
  }

  /// Puts subtitles into the folder of a video. On a computer the player only
  /// looks for those with the name of the video, since others beside it can
  /// belong to other episodes.
  Future<File> _takeSubtitles(
    File file, {
    required File video,
    required Directory into,
  }) async {
    final name = path.basename(file.path);
    if (!isDesktop) return moveFile(file, path.join(into.path, name));
    final stem = path.basenameWithoutExtension(video.path);
    // The player finds these by itself.
    if (path.equals(file.parent.path, video.parent.path) &&
        name.startsWith(stem)) {
      return file;
    }
    return file.copy(path.join(
        into.path, name.startsWith(stem) || stem.isEmpty ? name : '$stem.$name'));
  }

  /// Makes room for another video of the episode.
  Future<void> _clear(DownloadRecord record, int episode) async {
    if (!record.episodes.containsKey(episode)) return;
    _stop(record.key, episode);
    await _manager.deleteEpisodeFiles(record, episode);
    record.episodes.remove(episode);
  }

  void _stop(String recordKey, int episode) {
    _manager.cancel(recordKey, episode);
    _speeds.remove(_taskKey(recordKey, episode));
  }

  /// Downloads a link, or goes on where it was paused.
  Future<void> download(ShowVideo video) async {
    final record = _repository.getRecord(video.recordKey);
    final known = record?.episodes[video.number];
    if (record == null || known == null || !isLink(video)) return;
    // A copy, since the download that was paused may still be stopping.
    final episode = _copyEpisode(known)
      ..status = DownloadStatus.pending
      ..errorMessage = '';
    await _repository.updateEpisode(record.key, video.number, episode);
    _refreshRecord(record.key);
    await _manager.enqueue(DownloadRequest(record, episode));
  }

  Future<void> pause(ShowVideo video) async {
    _manager.pause(video.recordKey, video.number);
    final episode =
        _repository.getRecord(video.recordKey)?.episodes[video.number];
    if (episode == null) return;
    episode.status = DownloadStatus.paused;
    await _repository.updateEpisode(video.recordKey, video.number, episode);
    _refreshRecord(video.recordKey);
  }

  Future<void> delete(ShowVideo video) async {
    final record = _repository.getRecord(video.recordKey);
    if (record == null) return;
    _stop(record.key, video.number);
    try {
      await _manager.deleteEpisodeFiles(record, video.number);
      await _repository.deleteEpisode(record.key, video.number);
    } catch (e, stackTrace) {
      KazumiLogger().e('VideosController: failed to delete a video',
          error: e, stackTrace: stackTrace);
      rethrow;
    } finally {
      _refreshRecord(record.key);
    }
  }

  /// Every video of a show.
  Future<void> deleteAll(int showId) async {
    for (final record in _repository
        .getAllRecords()
        .where((record) => record.bangumiId == showId)
        .toList()) {
      for (final number in record.episodes.keys) {
        _stop(record.key, number);
      }
      try {
        await _manager.deleteRecordFiles(record);
        await _repository.deleteRecord(record.key);
      } finally {
        _refreshRecord(record.key);
      }
    }
  }

  static DownloadRecord _copyRecord(DownloadRecord record) => DownloadRecord(
        record.bangumiId,
        record.bangumiName,
        record.bangumiCover,
        record.pluginName,
        record.episodes.map(
            (number, episode) => MapEntry(number, _copyEpisode(episode))),
        record.createdAt,
      );

  static DownloadEpisode _copyEpisode(DownloadEpisode episode) =>
      DownloadEpisode(
        episode.episodeNumber,
        episode.episodeName,
        episode.road,
        episode.status,
        episode.progressPercent,
        episode.totalSegments,
        episode.downloadedSegments,
        episode.localM3u8Path,
        episode.downloadDirectory,
        episode.networkM3u8Url,
        episode.completedAt,
        episode.errorMessage,
        episode.totalBytes,
        episode.episodePageUrl,
      );
}
