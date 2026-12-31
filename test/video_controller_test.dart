import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/pages/history/history_controller.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/pages/player/controller/player_playback_controller.dart';
import 'package:kazumi/pages/player/player_controller.dart';
import 'package:kazumi/pages/video/video_controller.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';
import 'package:kazumi/repositories/download_repository.dart';
import 'package:kazumi/repositories/history_repository.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/services/download/download_manager.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'support/fake_modules.dart';

/// Remembers what it was asked to open.
class _Player extends Fake implements PlayerController {
  final opened = <PlaybackInitParams>[];

  @override
  final _Playback playback = _Playback();

  @override
  Future<bool> init(PlaybackInitParams params) async {
    opened.add(params);
    playback
      ..startOffset = params.offset
      ..playerPosition = Duration.zero;
    return true;
  }

  @override
  Future<void> stop() async => playback.playerPosition = Duration.zero;
}

class _Playback extends Fake implements PlayerPlaybackController {
  @override
  String? failure;

  @override
  int startOffset = 0;

  @override
  Duration playerPosition = Duration.zero;
}

void main() {
  late Directory root;
  late FakeSite site;
  late ModulesController modules;
  late _Histories histories;
  late _Player player;
  late VideoPageController video;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = await Directory.systemTemp.createTemp('starumi_video_');
    PathProviderPlatform.instance = _Paths(root.path);
    Hive.init(root.path);
    await GStorage.init();
    DioFactory.apiDio.httpClientAdapter = _Nothing();
  });

  tearDownAll(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  setUp(() async {
    modules = ModulesController(
      store: FakeStore(),
      server: FakeServer(),
      startScript: FakeSites({'Site': site = FakeSite()}).start,
      rest: Duration.zero,
      detailsOf: (_, {total}) async => const [],
    );
    for (final episode in ['e1', 'e2']) {
      site.streams[episode] = {
        'streams': [
          for (final name in ['SUB', 'DUB'])
            {
              'title': name,
              'streamUrl': 'https://media.example/$episode/$name',
              'headers': {'Referer': 'https://site.example/$name'},
            },
        ],
      };
    }
    await modules.add(foundModule('Site'));
    player = _Player();
    video = VideoPageController(
        HistoryController(histories = _Histories()),
        VideosController(DownloadRepository(), DownloadManager()),
        modules);
    addTearDown(video.dispose);
  });

  Future<void> open(int episode) async {
    video.applyPlaybackArgs(VideoPlaybackArgs(show: _frieren, episode: episode));
    await video.changeEpisode(episode, playerController: player);
  }

  test('plays what a module has', () async {
    await open(2);
    final opened = player.opened.single;
    expect(opened.videoUrl, 'https://media.example/e2/SUB');
    expect(opened.headers['Referer'], 'https://site.example/SUB');
    expect((opened.episode, opened.offset, opened.isPrivate), (2, 0, true));
    expect((video.playingEpisode, video.errorMessage), (2, null));
    expect(video.moduleVideo!.streams, hasLength(2));

    await video.changeEpisode(3, playerController: player);
    expect(video.moduleVideo!.streams, hasLength(1));
  });

  test('asks a module when the saved link isn\'t a video', () async {
    await video.videosController.addLink(
        _frieren, 1, Uri.parse('https://media.example/page'));
    await open(1);
    expect(player.opened.single.videoUrl, 'https://media.example/page');
    expect(player.opened.single.isPrivate, isFalse);

    player.playback.failure = 'This link doesn\'t lead to a video';
    expect(video.skipBrokenLink(playerController: player), isTrue);
    await pumpEventQueue();
    expect(player.playback.failure, isNull);
    expect(player.opened.last.videoUrl, 'https://media.example/e1/SUB');
    // The module's own streams have another way to go on.
    expect(video.skipBrokenLink(playerController: player), isFalse);

    // It isn't tried again, until the app is opened anew.
    await video.changeEpisode(1, playerController: player);
    expect(player.opened.last.videoUrl, 'https://media.example/e1/SUB');
  });

  test('goes on where it was with another stream', () async {
    await open(1);
    player.playback.playerPosition = const Duration(minutes: 5);
    final dub = video.moduleVideo!.streams.last;
    await video.changeStream(dub, playerController: player);
    var opened = player.opened.last;
    expect((opened.videoUrl, opened.offset),
        ('https://media.example/e1/DUB', 300));
    expect(video.moduleVideo!.stream, dub);
    expect(video.playingEpisode, 1);

    // One that couldn't be opened has got nowhere.
    await video.changeStream(video.moduleVideo!.streams.first,
        playerController: player);
    opened = player.opened.last;
    expect((opened.videoUrl, opened.offset),
        ('https://media.example/e1/SUB', 300));

    // What was chosen last is what the next episode begins with.
    await video.changeStream(dub, playerController: player);
    await video.changeEpisode(2, playerController: player);
    opened = player.opened.last;
    expect((opened.videoUrl, opened.offset),
        ('https://media.example/e2/DUB', 0));
  });

  test('goes on where an episode was left', () async {
    histories.progress = Progress(1, 0, 90000);
    await open(1);
    expect(player.opened.single.offset, 90);
  });

  test('says why there is nothing to play', () async {
    site.missing = {'e1'};
    await open(1);
    expect(player.opened, isEmpty);
    expect(video.errorMessage, contains('found no video'));
    expect((video.moduleVideo, video.loading), (null, false));

    await modules.setOn(modules.modules.single, false);
    await video.changeEpisode(1, playerController: player);
    expect(video.errorMessage, 'Episode 1 has no video yet');
  });
}

final _frieren = BangumiItem(
  id: 1,
  type: 2,
  name: 'Frieren: Beyond Journey\'s End',
  nameCn: 'Frieren: Beyond Journey\'s End',
  summary: '',
  airDate: '',
  airWeekday: 0,
  rank: 0,
  images: {'format': 'TV'},
  tags: [],
  alias: [],
  ratingScore: 0,
  votes: 0,
  votesCount: [],
  info: '',
);

class _Histories implements IHistoryRepository {
  Progress? progress;

  @override
  Progress? findProgress(int showId, int episode) => progress;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

/// No server knows anything.
class _Nothing implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options,
          Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async =>
      ResponseBody.fromString('{}', 200, headers: {
        'content-type': ['application/json'],
      });

  @override
  void close({bool force = false}) {}
}

class _Paths extends PathProviderPlatform {
  _Paths(this.root);

  final String root;

  @override
  Future<String?> getApplicationSupportPath() async => root;

  @override
  Future<String?> getTemporaryPath() async => root;
}
