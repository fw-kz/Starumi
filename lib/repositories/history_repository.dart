import 'package:hive_ce/hive.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/constants.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/services/sync/history_sync_service.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/storage/history_storage_coordinator.dart';

typedef HistoryProgressSyncAppender = Future<void> Function({
  required History history,
  required int episode,
  required int progressMs,
  required int updatedAt,
});

typedef HistoryDeleteSyncAppender = Future<void> Function(History history);

typedef HistoryClearSyncAppender = Future<void> Function();

/// What was watched, with one entry per show.
abstract class IHistoryRepository {
  /// Emits once for everything that is written, deleted or cleared. All of it
  /// goes through this repository.
  Stream<void> get changes;

  /// The show watched last comes first.
  List<History> getAllHistories();

  History? getHistory(int showId);

  /// Writes down how far an episode was watched.
  ///
  /// Within [nearEndWatchedThreshold] of the end it counts as watched and
  /// starts from the beginning next time. A [duration] of zero is unknown.
  Future<void> updateHistory({
    required BangumiItem show,
    required int episode,
    required String episodeName,
    required Duration progress,
    Duration duration = Duration.zero,
  });

  Progress? findProgress(int showId, int episode);

  Future<void> deleteHistory(History history);

  Future<void> clearAllHistories();

  bool getPrivateMode();
}

class HistoryRepository implements IHistoryRepository {
  HistoryRepository({
    Box<History>? historiesBox,
    bool Function()? privateModeReader,
    HistoryProgressSyncAppender? progressSyncAppender,
    HistoryDeleteSyncAppender? deleteSyncAppender,
    HistoryClearSyncAppender? clearSyncAppender,
  })  : _historiesBox = historiesBox ?? GStorage.histories,
        _privateModeReader = privateModeReader ??
            (() => GStorage.getSetting(SettingsKeys.privateMode)),
        _progressSyncAppender = progressSyncAppender ?? _appendProgressSync,
        _deleteSyncAppender = deleteSyncAppender ?? _appendDeleteSync,
        _clearSyncAppender = clearSyncAppender ?? _appendClearSync;

  final Box<History> _historiesBox;
  final bool Function() _privateModeReader;
  final HistoryProgressSyncAppender _progressSyncAppender;
  final HistoryDeleteSyncAppender _deleteSyncAppender;
  final HistoryClearSyncAppender _clearSyncAppender;
  final HistoryStorageCoordinator _storageCoordinator =
      HistoryStorageCoordinator();

  static Future<void> _appendProgressSync({
    required History history,
    required int episode,
    required int progressMs,
    required int updatedAt,
  }) async {
    final historySyncService = HistorySyncService();
    await historySyncService.appendSafely(
      () => historySyncService.appendUpsertProgress(
        history: history,
        episode: episode,
        road: 0,
        progressMs: progressMs,
        updatedAt: updatedAt,
      ),
    );
  }

  static Future<void> _appendDeleteSync(History history) async {
    final historySyncService = HistorySyncService();
    await historySyncService.appendSafely(
      () => historySyncService.appendDeleteHistory(history),
    );
  }

  static Future<void> _appendClearSync() async {
    final historySyncService = HistorySyncService();
    await historySyncService.appendSafely(
      () => historySyncService.appendClearAll(),
    );
  }

  @override
  Stream<void> get changes => _historiesBox.watch();

  /// Stored are up to several entries of a show: the ones of its sources from
  /// before 0.8.1, which syncing can bring back at any time.
  Iterable<History> _entriesOf(int showId) =>
      _historiesBox.values.where((entry) => entry.bangumiItem.id == showId);

  static History _join(List<History> entries) {
    final last = entries.reduce(
        (a, b) => b.lastWatchTime.isAfter(a.lastWatchTime) ? b : a);
    final joined = History(
      last.bangumiItem,
      last.lastWatchEpisode,
      History.own,
      last.lastWatchTime,
      '',
      last.lastWatchEpisodeName,
      entryKind: HistoryEntryKind.offline,
    );
    for (final entry in entries) {
      for (final progress in entry.progresses.values) {
        final updatedAt = progress.effectiveUpdatedAtMs(entry.lastWatchTime);
        final known = joined.progresses[progress.episode];
        if (known != null && known.updatedAtMs >= updatedAt) continue;
        joined.progresses[progress.episode] = Progress(
          progress.episode,
          0,
          progress.progress.inMilliseconds,
          updatedAtMs: updatedAt,
        );
      }
    }
    return joined;
  }

  @override
  List<History> getAllHistories() {
    try {
      final byShow = <int, List<History>>{};
      for (final entry in _historiesBox.values) {
        (byShow[entry.bangumiItem.id] ??= []).add(entry);
      }
      return [for (final entries in byShow.values) _join(entries)]
        ..sort((a, b) => b.lastWatchTime.compareTo(a.lastWatchTime));
    } catch (e, stackTrace) {
      KazumiLogger().e(
        'GStorage: get all histories failed',
        error: e,
        stackTrace: stackTrace,
      );
      return [];
    }
  }

  @override
  History? getHistory(int showId) {
    try {
      final entries = _entriesOf(showId).toList();
      return entries.isEmpty ? null : _join(entries);
    } catch (e, stackTrace) {
      KazumiLogger().e(
        'GStorage: get history failed. show=$showId',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  @override
  Future<void> updateHistory({
    required BangumiItem show,
    required int episode,
    required String episodeName,
    required Duration progress,
    Duration duration = Duration.zero,
  }) async {
    if (duration > Duration.zero &&
        progress >= duration - nearEndWatchedThreshold) {
      progress = Duration.zero;
    }
    await _storageCoordinator.run(() async {
      try {
        if (episode <= 0 || getPrivateMode()) return;

        final now = DateTime.now();
        final nowMs = now.millisecondsSinceEpoch;
        final key = History.scopedKey(
          History.own,
          show,
          HistoryEntryKind.offline,
        );
        final history = _historiesBox.get(key) ??
            History(
              show,
              episode,
              History.own,
              now,
              '',
              episodeName,
              entryKind: HistoryEntryKind.offline,
            );
        history.lastWatchEpisode = episode;
        history.lastWatchTime = now;
        history.lastWatchEpisodeName = episodeName;
        history.progresses[episode] = Progress(
          episode,
          0,
          progress.inMilliseconds,
          updatedAtMs: nowMs,
        );

        await _historiesBox.put(key, history);
        await _progressSyncAppender(
          history: history,
          episode: episode,
          progressMs: progress.inMilliseconds,
          updatedAt: nowMs,
        );
      } catch (e, stackTrace) {
        KazumiLogger().e(
          'GStorage: update history failed. show=${show.name}, episode=$episode',
          error: e,
          stackTrace: stackTrace,
        );
      }
    });
  }

  @override
  Progress? findProgress(int showId, int episode) =>
      getHistory(showId)?.progresses[episode];

  @override
  Future<void> deleteHistory(History history) async {
    await _storageCoordinator.run(() async {
      try {
        for (final key in _historiesBox.keys.toList()) {
          final entry = _historiesBox.get(key);
          if (entry?.bangumiItem.id != history.bangumiItem.id) continue;
          await _historiesBox.delete(key);
          await _deleteSyncAppender(entry!);
        }
      } catch (e, stackTrace) {
        KazumiLogger().e(
          'GStorage: delete history failed. show=${history.bangumiItem.name}',
          error: e,
          stackTrace: stackTrace,
        );
      }
    });
  }

  @override
  Future<void> clearAllHistories() async {
    await _storageCoordinator.run(() async {
      try {
        await _historiesBox.clear();
        await _clearSyncAppender();
      } catch (e, stackTrace) {
        KazumiLogger().e(
          'GStorage: clear all histories failed',
          error: e,
          stackTrace: stackTrace,
        );
      }
    });
  }

  @override
  bool getPrivateMode() {
    try {
      return _privateModeReader();
    } catch (e, stackTrace) {
      KazumiLogger().e(
        'GStorage: get private mode setting failed, using default false',
        error: e,
        stackTrace: stackTrace,
      );
      return false;
    }
  }
}
