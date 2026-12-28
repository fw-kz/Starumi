import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/navigation.dart';
import 'package:kazumi/pages/collect/collect_controller.dart';
import 'package:kazumi/pages/history/history_controller.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/pages/player/player_controller.dart';
import 'package:kazumi/pages/video/video_controller.dart';
import 'package:kazumi/pages/video/video_page.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';
import 'package:kazumi/repositories/collect_crud_repository.dart';
import 'package:kazumi/repositories/download_repository.dart';
import 'package:kazumi/repositories/history_repository.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/services/download/download_manager.dart';
import 'package:kazumi/services/player/audio_controller.dart';
import 'package:kazumi/services/player/skip_times.dart';
import 'package:kazumi/services/shaders/shader_asset_service.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'support/fake_modules.dart';

/// Shows no picture, but has the buttons of the real one.
class _Player extends PlayerController {
  _Player() : super(ShaderAssetService(), AudioController());

  /// The addresses of the videos, in the order in which they were opened.
  final opened = <String>[];

  /// Those that can't be opened.
  final broken = <String>{};

  @override
  Future<bool> init(PlaybackInitParams params) async {
    opened.add(params.videoUrl);
    videoUrl = params.videoUrl;
    isPrivate = params.isPrivate;
    bangumiId = params.bangumiId;
    currentEpisode = params.episode;
    playback
      ..resetForInit()
      ..isBuffering = false
      ..loading = false;
    if (broken.contains(params.videoUrl)) playback.failure = 'It is gone';
    return true;
  }

  final sought = <Duration>[];

  @override
  Future<void> seek(Duration duration, {bool enableSync = true}) async =>
      sought.add(duration);

  @override
  Future<void> stop() async {}

  @override
  void beginShutdown() {}
}

void main() {
  late Directory root;
  late _Player player;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = await Directory.systemTemp.createTemp('starumi_page_');
    PathProviderPlatform.instance = _Paths(root.path);
    Hive.init(root.path);
    await GStorage.init();
    DioFactory.apiDio.httpClientAdapter = _Nothing();
  });

  tearDownAll(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  /// Lets time pass. The player never comes to rest by itself.
  Future<void> pass(WidgetTester tester, {int seconds = 1}) async {
    for (var i = 0; i < seconds * 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// The size of the phone, held upright or sideways.
  void hold(WidgetTester tester, {required bool sideways}) => tester.view
    ..physicalSize = sideways ? const Size(874, 402) : const Size(402, 874)
    ..padding = sideways
        ? const FakeViewPadding(left: 62, right: 62, bottom: 20)
        : const FakeViewPadding(top: 62, bottom: 34);

  /// Opens the first episode of what a module has, in two streams.
  Future<void> open(WidgetTester tester) async {
    final site = FakeSite()
      ..streams['e1'] = {
        'streams': [
          for (final name in ['1080p', '720p'])
            {'title': name, 'streamUrl': 'https://media.example/e1/$name'},
        ],
      };
    final modules = ModulesController(
      store: FakeStore(),
      server: FakeServer(),
      startScript: FakeSites({'Site': site}).start,
      rest: Duration.zero,
      detailsOf: (_, {total}) async => const [],
    );
    await modules.add(foundModule('Site'));

    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    hold(tester, sideways: false);
    // iOS turns the app when it is asked to.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setPreferredOrientations') {
        hold(tester, sideways: '${call.arguments}'.contains('landscape'));
      }
      return null;
    });
    await tester.pumpWidget(ModularApp(
      key: UniqueKey(),
      module: createModule(
        register: (c) => c
          ..addSingleton<CollectController>(
              () => CollectController(CollectCrudRepository()))
          ..route(
            '/',
            child: (context, _) => Scaffold(
              body: TextButton(
                onPressed: () => context.pushNamed('/video/'),
                child: const Text('Play'),
              ),
            ),
          )
          ..route(
            '/video/',
            child: (_, _) => VideoPage(
              args: VideoPlaybackArgs(show: _frieren, episode: 1),
              playerController: player,
              videoPageController: VideoPageController(
                HistoryController(_Histories()),
                VideosController(DownloadRepository(), DownloadManager()),
                modules,
              ),
            ),
          ),
      ),
      navigatorKey: rootNavigatorKey,
      navigatorObservers: [KazumiDialog.observer],
      child: Builder(
        builder: (context) => MaterialApp.router(
            routerConfig: ModularApp.routerConfigOf(context)),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play'));
    await pass(tester);
  }

  /// Presses a button over the picture, which hides them after a while.
  Future<void> press(WidgetTester tester, String label) async {
    final button = find.bySemanticsLabel(label).hitTestable();
    if (button.evaluate().isEmpty) {
      await tester.tapAt(const Offset(130, 105));
      await pass(tester);
    }
    await tester.tap(button);
    await pass(tester);
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await pass(tester);
  }

  /// The page has timers of its own, which end with it.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await pass(tester, seconds: 10);
  }

  testWidgets('another stream, the next episode and the way back',
      (tester) async {
    player = _Player();
    await open(tester);
    expect(player.opened, ['https://media.example/e1/1080p']);
    await press(tester, 'More options');
    expect(find.text('1080p'), findsOneWidget);
    await tap(tester, 'Stream');
    await tap(tester, '720p');
    expect(player.opened.last, 'https://media.example/e1/720p');

    // In full screen the options are over the picture, and a tap beside them
    // closes them.
    await press(tester, 'Full screen');
    expect(tester.view.physicalSize.width, 874);
    await press(tester, 'More options');
    expect(find.text('720p'), findsOneWidget);
    await tester.tapAt(const Offset(175, 120));
    await pass(tester, seconds: 6);
    expect(find.text('Options'), findsNothing);
    await press(tester, 'Next episode');
    expect(player.opened.last, 'https://media.example/e2.m3u8');
    // This one has a single stream, so there is nothing to choose.
    await press(tester, 'More options');
    expect(find.text('Video details'), findsOneWidget);
    expect(find.text('Stream'), findsNothing);
    await tester.tapAt(const Offset(175, 120));
    await pass(tester);

    await press(tester, 'Back');
    expect(tester.view.physicalSize.width, 402);
    expect(find.byType(VideoPage), findsOneWidget);
    await press(tester, 'Back');
    expect(find.byType(VideoPage), findsNothing);
    await close(tester);
  });

  testWidgets('the opening can be skipped', (tester) async {
    player = _Player();
    await open(tester);
    expect(find.text('Skip opening'), findsNothing);
    player.skipParts.value = const [
      SkipPart(SkipKind.opening, Duration.zero, Duration(seconds: 90)),
    ];
    await pass(tester);
    await press(tester, 'Skip opening');
    expect(player.sought, [const Duration(seconds: 90)]);
    await close(tester);
  });

  testWidgets('a stream that can\'t be played gives way to the next',
      (tester) async {
    player = _Player()..broken.add('https://media.example/e1/1080p');
    await open(tester);
    expect(player.opened, [
      'https://media.example/e1/1080p',
      'https://media.example/e1/720p',
    ]);
    expect(find.text('Can\'t play this video'), findsNothing);
    await close(tester);
  });

  testWidgets('without a stream that plays, one can be chosen again',
      (tester) async {
    const all = ['https://media.example/e1/1080p', 'https://media.example/e1/720p'];
    player = _Player()..broken.addAll(all);
    await open(tester);
    expect(player.opened, all);
    expect(find.text('Can\'t play this video'), findsOneWidget);
    expect(find.text('It is gone'), findsOneWidget);
    player.broken.clear();
    await tap(tester, 'Try another stream');
    await tap(tester, '1080p');
    expect(player.opened, [...all, all.first]);
    expect(find.text('Can\'t play this video'), findsNothing);
    await close(tester);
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
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName == #getAllHistories ? const <Never>[] : null;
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
