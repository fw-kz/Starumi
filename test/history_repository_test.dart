import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/bangumi/bangumi_tag.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/repositories/history_repository.dart';
import 'package:kazumi/services/storage/history_storage_coordinator.dart';

void main() {
  late Directory tempDir;
  late Box<History> historiesBox;
  late bool privateMode;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('kazumi_history_test_');
    Hive.init(tempDir.path);
    _registerAdapters();
    historiesBox = await Hive.openBox<History>('histories');
  });

  setUp(() async {
    privateMode = false;
    await historiesBox.clear();
  });

  tearDownAll(() async {
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  HistoryRepository create({HistoryProgressSyncAppender? appendProgress}) =>
      HistoryRepository(
        historiesBox: historiesBox,
        privateModeReader: () => privateMode,
        progressSyncAppender: appendProgress ?? _noopHistorySync,
        deleteSyncAppender: _noopDeleteSync,
        clearSyncAppender: _noopClearSync,
      );

  test('writes down how far an episode was watched', () async {
    final repository = create();
    final show = _item(1);
    await repository.updateHistory(
      show: show,
      episode: 1,
      episodeName: 'The Start',
      progress: const Duration(seconds: 10),
    );
    await repository.updateHistory(
      show: show,
      episode: 2,
      episodeName: '',
      progress: const Duration(seconds: 30),
    );

    expect(historiesBox.length, 1);
    final history = repository.getHistory(show.id)!;
    expect(history.lastWatchEpisode, 2);
    expect(history.lastWatchEpisodeName, isEmpty);
    expect(repository.findProgress(show.id, 1)!.progress.inSeconds, 10);
    expect(repository.findProgress(show.id, 2)!.progress.inSeconds, 30);
    expect(repository.findProgress(show.id, 3), isNull);
    expect(repository.getHistory(2), isNull);
  });

  group('entries from before 0.8.1', () {
    History old(int showId, String source, DateTime watched,
        Map<int, (int, int)> progresses,
        {String kind = HistoryEntryKind.online}) {
      final history = History(_item(showId), progresses.keys.last, source,
          watched, 'https://example.com/$source', '第1话',
          entryKind: kind, episodePageUrl: '/1');
      for (final MapEntry(key: episode, value: (seconds, updatedAt))
          in progresses.entries) {
        history.progresses[episode] =
            Progress(episode, 1, seconds * 1000, updatedAtMs: updatedAt);
      }
      return history;
    }

    Future<void> store(List<History> entries) async {
      for (final entry in entries) {
        await historiesBox.put(entry.key, entry);
      }
    }

    test('are told as one, each episode as it was watched last', () async {
      await store([
        old(1, 'one', DateTime(2026, 3, 1), {1: (100, 10), 2: (200, 20)}),
        old(1, 'two', DateTime(2026, 5, 1), {2: (50, 30), 3: (300, 25)}),
        old(1, 'two', DateTime(2026, 4, 1), {3: (10, 5)},
            kind: HistoryEntryKind.offline),
        old(2, 'one', DateTime(2026, 6, 1), {7: (70, 0)}),
      ]);
      final histories = create().getAllHistories();

      expect(histories.map((history) => history.bangumiItem.id), [2, 1]);
      final joined = histories.last;
      expect(joined.lastWatchEpisode, 3);
      expect(joined.lastWatchTime, DateTime(2026, 5, 1));
      expect(
        joined.progresses.map((episode, progress) =>
            MapEntry(episode, progress.progress.inSeconds)),
        {1: 100, 2: 50, 3: 300},
      );
    });

    test('go on in the entry of today', () async {
      await store([
        old(1, 'one', DateTime(2026, 3, 1), {4: (400, 10)}),
      ]);
      final repository = create();
      await repository.updateHistory(
        show: _item(1),
        episode: 5,
        episodeName: '',
        progress: const Duration(seconds: 5),
      );

      expect(historiesBox.length, 2);
      final history = repository.getAllHistories().single;
      expect(history.lastWatchEpisode, 5);
      expect(history.progresses.keys, unorderedEquals([4, 5]));
    });

    test('are deleted together', () async {
      await store([
        old(1, 'one', DateTime(2026, 3, 1), {1: (100, 10)}),
        old(1, 'two', DateTime(2026, 5, 1), {2: (50, 30)}),
        old(2, 'one', DateTime(2026, 6, 1), {7: (70, 0)}),
      ]);
      final repository = create();
      await repository.deleteHistory(repository.getHistory(1)!);

      expect(repository.getHistory(1), isNull);
      expect(historiesBox.values.single.bangumiItem.id, 2);
    });
  });

  test('does not record history when private mode is enabled', () async {
    privateMode = true;
    final repository = create();
    await repository.updateHistory(
      show: _item(3),
      episode: 1,
      episodeName: '',
      progress: const Duration(seconds: 10),
    );

    expect(historiesBox.values, isEmpty);
    expect(repository.getHistory(3), isNull);
  });

  test('stores zero progress when position is near the end of the video',
      () async {
    final repository = create();
    Future<Duration> watch(Duration progress, {Duration? of}) async {
      await repository.updateHistory(
        show: _item(5),
        episode: 1,
        episodeName: '',
        progress: progress,
        duration: of ?? Duration.zero,
      );
      return repository.findProgress(5, 1)!.progress;
    }

    const end = Duration(minutes: 23, seconds: 57);
    const total = Duration(minutes: 24);
    expect(await watch(end, of: total), Duration.zero);
    expect(await watch(const Duration(minutes: 20), of: total),
        const Duration(minutes: 20));
    expect(await watch(end), end);
  });

  test('serializes repository writes with snapshot reconciliation', () async {
    final appendStarted = Completer<void>();
    final allowAppendToFinish = Completer<void>();
    final repository = create(
      appendProgress: ({
        required history,
        required episode,
        required progressMs,
        required updatedAt,
      }) async {
        appendStarted.complete();
        await allowAppendToFinish.future;
      },
    );

    final update = repository.updateHistory(
      show: _item(4),
      episode: 1,
      episodeName: '',
      progress: const Duration(seconds: 10),
    );
    await appendStarted.future;

    var reconciliationStarted = false;
    final reconciliation = HistoryStorageCoordinator().run(() async {
      reconciliationStarted = true;
    });
    await Future<void>.delayed(Duration.zero);
    expect(reconciliationStarted, isFalse);

    allowAppendToFinish.complete();
    await update;
    await reconciliation;
    expect(reconciliationStarted, isTrue);
  });
}

Future<void> _noopHistorySync({
  required History history,
  required int episode,
  required int progressMs,
  required int updatedAt,
}) async {}

Future<void> _noopDeleteSync(History history) async {}

Future<void> _noopClearSync() async {}

void _registerAdapters() {
  if (!Hive.isAdapterRegistered(1)) {
    Hive.registerAdapter(HistoryAdapter());
  }
  if (!Hive.isAdapterRegistered(2)) {
    Hive.registerAdapter(ProgressAdapter());
  }
  if (!Hive.isAdapterRegistered(3)) {
    Hive.registerAdapter(BangumiItemAdapter());
  }
  if (!Hive.isAdapterRegistered(6)) {
    Hive.registerAdapter(BangumiTagAdapter());
  }
}

BangumiItem _item(int id) {
  return BangumiItem(
    id: id,
    type: 2,
    name: 'subject $id',
    nameCn: '条目 $id',
    summary: '',
    airDate: '2026-01-01',
    airWeekday: 4,
    rank: 0,
    images: const {
      'large': '',
      'common': '',
      'medium': '',
      'small': '',
      'grid': '',
    },
    tags: const <BangumiTag>[],
    alias: const [],
    ratingScore: 0,
    votes: 0,
    votesCount: const [],
    info: '',
  );
}
