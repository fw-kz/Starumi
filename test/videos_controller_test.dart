import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/pages/video/episode_labels.dart';
import 'package:kazumi/pages/videos/play_episode.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';
import 'package:kazumi/repositories/download_repository.dart';
import 'package:kazumi/services/download/download_manager.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late PathProviderPlatform originalPaths;
  late VideosController videos;
  final show = _show(1);

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('starumi_videos_');
    originalPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(root.path);
    Hive.init(root.path);
    await GStorage.init();
  });

  setUp(() async {
    await GStorage.downloads.clear();
    videos = VideosController(DownloadRepository(), DownloadManager());
    await videos.init();
  });

  tearDownAll(() async {
    await Hive.close();
    PathProviderPlatform.instance = originalPaths;
    await root.delete(recursive: true);
  });

  Future<File> file(String name, [String content = 'video']) async {
    final file = File(path.join(root.path, 'chosen', name));
    await file.create(recursive: true);
    return file.writeAsString(content);
  }

  /// A download of a source, as versions before 0.8.1 left them.
  Future<void> old(String source, int episode, int status) async {
    final folder = Directory(
        path.join(root.path, 'downloads', '1_$source', '$episode'));
    await folder.create(recursive: true);
    final video = File(path.join(folder.path, 'video.mp4'));
    if (status == DownloadStatus.completed) await video.writeAsString('old');
    await GStorage.downloads.put(
      '${source}_1',
      DownloadRecord(1, 'A show', '', source, {
        episode: DownloadEpisode(
          episode, '第$episode话', 0, status, 1, 1, 1, video.path, folder.path,
          'https://source.test/$episode', null, '', 3, '/watch/$episode', //
        ),
      }, DateTime(2026)),
    );
    videos.refresh();
  }

  test('a file moves into the app with its subtitles', () async {
    final chosen = await file('Show 5.MKV');
    await videos.addFile(show, 5, chosen,
        name: 'The Way Back',
        subtitles: [await file('Show 5.en.srt', 'subtitles')]);

    final video = videos.videoOf(show.id, 5)!;
    final playable = videos.playable(video)!;
    expect(playable.isFile, isTrue);
    expect(path.basename(playable.address), 'video.mkv');
    expect(File(playable.address).readAsStringSync(), 'video');
    expect(chosen.existsSync(), isFalse);
    // The player looks beside the file by itself.
    expect(playable.subtitleFolder, isNull);
    expect(
        File(path.join(path.dirname(playable.address), 'Show 5.en.srt'))
            .existsSync(),
        isTrue);
    expect(video.episode.episodeName, 'The Way Back');
    expect(video.episode.totalBytes, 5);
    expect(videos.playableOf(show.id), [5]);
    expect(videos.shows.single.name, 'A show');
  });

  test('what is stored is still there after a restart', () async {
    await videos.addFile(show, 1, await file('1.mp4'));
    await videos.addLink(show, 2, Uri.parse('https://example.com/2.mp4'));
    final again = VideosController(DownloadRepository(), DownloadManager());
    await again.init();
    expect(again.playableOf(show.id), [1, 2]);
  });

  test('another video takes the place of the one before', () async {
    await videos.addFile(show, 5, await file('one.mkv', 'one'));
    final before = videos.playable(videos.videoOf(show.id, 5)!)!.address;
    await videos.addFile(show, 5, await file('two.mp4', 'two'));

    final after = videos.playable(videos.videoOf(show.id, 5)!)!.address;
    expect(File(after).readAsStringSync(), 'two');
    expect(File(before).existsSync(), isFalse);
    expect(videos.videosOf(show.id), hasLength(1));
  });

  test('a link plays from where it is', () async {
    await videos.addLink(show, 3, Uri.parse('https://example.com/3.mp4'));
    final video = videos.videoOf(show.id, 3)!;
    expect(videos.isLink(video), isTrue);
    expect(videos.playable(video),
        (address: 'https://example.com/3.mp4', isFile: false, subtitleFolder: null));
    expect(downloadStatusLabel(video.episode), 'Plays from a link');

    final subtitles = await videos.addSubtitles(video, await file('3.ass'));
    expect(File(subtitles).existsSync(), isTrue);
    expect(videos.playable(videos.videoOf(show.id, 3)!)!.subtitleFolder,
        path.dirname(subtitles));
  });

  test('a deleted video leaves nothing behind', () async {
    await videos.addFile(show, 1, await file('1.mkv'));
    await videos.addFile(show, 2, await file('2.mkv'));
    final video = videos.videoOf(show.id, 1)!;
    final folder = path.dirname(videos.playable(video)!.address);
    await videos.delete(video);
    expect(videos.playableOf(show.id), [2]);
    expect(Directory(folder).existsSync(), isFalse);

    await videos.deleteAll(show.id);
    expect(videos.shows, isEmpty);
    expect(GStorage.downloads.isEmpty, isTrue);
  });

  test('a file that is gone isn\'t played', () async {
    await videos.addFile(show, 1, await file('1.mkv'));
    final video = videos.videoOf(show.id, 1)!;
    await File(videos.playable(video)!.address).delete();
    expect(videos.playable(video), isNull);
  });

  group('downloads from before 0.8.1', () {
    test('play when they are complete', () async {
      await old('plugin', 1, DownloadStatus.completed);
      expect(videos.playableOf(show.id), [1]);
      expect(videos.isLink(videos.videoOf(show.id, 1)!), isFalse);
    });

    test('can only be deleted when they aren\'t', () async {
      await old('plugin', 1, DownloadStatus.paused);
      final video = videos.videoOf(show.id, 1)!;
      expect(videos.canPlay(video), isFalse);
      expect(videos.playable(video), isNull);
      await videos.download(video);
      expect(videos.videoOf(show.id, 1)!.episode.status, DownloadStatus.paused);
    });

    test('step back for what was added since', () async {
      await old('plugin', 1, DownloadStatus.completed);
      await videos.addFile(show, 1, await file('1.mkv', 'own'));
      final own = videos.playable(videos.videoOf(show.id, 1)!)!;
      expect(File(own.address).readAsStringSync(), 'own');
      expect(videos.videosOf(show.id), hasLength(1));
    });

    test('that were running are paused', () async {
      await old('plugin', 1, DownloadStatus.downloading);
      await videos.init();
      expect(videos.videoOf(show.id, 1)!.episode.status, DownloadStatus.paused);
    });
  });

  group('Play opens', () {
    History history(int last, {Duration at = const Duration(minutes: 5)}) =>
        History(show, last, History.own, DateTime(2026), '', '')
          ..progresses[last] = Progress(last, 0, at.inMilliseconds);

    test('the first video of a new show', () {
      expect(episodeToPlay(null, [3, 4]), 3);
      expect(episodeToPlay(null, []), isNull);
    });

    test('the episode a show was left at', () {
      expect(episodeToPlay(history(4), [3, 4, 5]), 4);
      expect(episodeToPlay(history(4), []), 4);
    });

    test('the next one with a video when that is over or has none', () {
      expect(episodeToPlay(history(4, at: Duration.zero), [3, 4, 6]), 6);
      expect(episodeToPlay(history(4), [3, 6]), 6);
      expect(episodeToPlay(history(4, at: Duration.zero), [3, 4]), 4);
    });
  });

  test('names that only repeat the number are left out', () {
    expect(properEpisodeName(5, '第5话'), isEmpty);
    expect(properEpisodeName(5, 'Episode 05'), isEmpty);
    expect(properEpisodeName(5, 'The 5 Swords'), 'The 5 Swords');
    expect(episodeLine(5, ''), 'Episode 5');
    expect(episodeLine(5, 'The Way Back'), '5. The Way Back');
    expect(episodeTitle(5, 'The Way Back'), 'Episode 5 · The Way Back');
  });
}

BangumiItem _show(int id) => BangumiItem(
      id: id,
      type: 2,
      name: 'A show',
      nameCn: '',
      summary: '',
      airDate: '',
      airWeekday: 0,
      rank: 0,
      images: {'large': ''},
      tags: [],
      alias: [],
      ratingScore: 0,
      votes: 0,
      votesCount: [],
      info: '12 episodes',
    );

class _Paths extends PathProviderPlatform {
  _Paths(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;

  @override
  Future<String?> getTemporaryPath() async => path;
}
