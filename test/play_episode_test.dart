import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/navigation.dart';
import 'package:kazumi/pages/history/history_controller.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/pages/videos/play_episode.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';
import 'package:kazumi/repositories/download_repository.dart';
import 'package:kazumi/repositories/history_repository.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/services/download/download_manager.dart';
import 'package:kazumi/services/modules/module_definition.dart';
import 'package:kazumi/services/modules/module_link.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'support/fake_jellyfin.dart';
import 'support/fake_modules.dart';

void main() {
  late Directory root;
  late JellyfinLibrary library;
  late LibraryServer server;
  late ModulesController modules;
  late _Videos videos;
  late _Histories histories;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = await Directory.systemTemp.createTemp('starumi_play_');
    PathProviderPlatform.instance = _Paths(root.path);
    Hive.init(root.path);
    await GStorage.init();
    DioFactory.apiDio.httpClientAdapter = _Nothing();
  });

  tearDownAll(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  setUp(() {
    server = LibraryServer(library = JellyfinLibrary());
    modules = ModulesController(
      store: FakeStore(),
      accounts: FakeAccounts(),
      server: server,
      detailsOf: (_, {total}) async => const [],
    );
    videos = _Videos();
    histories = _Histories();
  });

  Future<void> addJellyfin() async {
    final module = ModuleDefinition.read(exampleModule('jellyfin'));
    await modules.add(FoundModule(module),
        account: await modules.trySignIn(module, {
          'server': 'https://jellyfin.example',
          'username': 'kaito',
          'password': 'pass word',
        }));
  }

  /// Presses Play for [show], or for one of its episodes.
  Future<void> play(WidgetTester tester, BangumiItem show,
      {int? episode, bool settles = true}) async {
    tester.view
      ..physicalSize = const Size(400, 850)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ModularApp(
      key: UniqueKey(),
      module: createModule(
        register: (c) => c
          ..addSingleton<ModulesController>(() => modules)
          ..addSingleton<VideosController>(() => videos)
          ..addSingleton<HistoryController>(() => HistoryController(histories))
          ..route(
            '/',
            child: (context, _) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    unawaited(playEpisode(context, show, episode: episode)),
                child: const Text('Play'),
              ),
            ),
          )
          ..route(
            '/video/',
            child: (_, state) => Scaffold(
              body: Text('Playing episode '
                  '${(state.arguments! as VideoPlaybackArgs).episode}'),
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
    settles
        ? await tester.pumpAndSettle()
        : await tester.pump(const Duration(milliseconds: 400));
  }

  Finder plays(int episode) => find.text('Playing episode $episode');

  Future<void> close(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
  }

  testWidgets('an own video plays without asking anybody', (tester) async {
    await addJellyfin();
    final asked = server.asked;
    videos.own = [1, 2];
    await play(tester, _frieren);
    expect(plays(1), findsOneWidget);
    expect(server.asked, asked);
  });

  testWidgets('what a module has plays right away', (tester) async {
    await addJellyfin();
    await play(tester, _frieren);
    expect(plays(1), findsOneWidget);
    await play(tester, _frieren, episode: 3);
    expect(plays(3), findsOneWidget);
  });

  testWidgets('after the last own video a module goes on', (tester) async {
    await addJellyfin();
    videos.own = [1];
    histories.watched(_frieren, 1, position: Duration.zero);
    await play(tester, _frieren);
    expect(plays(2), findsOneWidget);
    // Without a next one it starts over.
    histories.watched(_frieren, 3, position: Duration.zero);
    await play(tester, _frieren);
    expect(plays(3), findsOneWidget);
    histories.watched(_frieren, 2, position: const Duration(minutes: 5));
    await play(tester, _frieren);
    expect(plays(2), findsOneWidget);
  });

  testWidgets('an episode that isn\'t there gets a video', (tester) async {
    await addJellyfin();
    await play(tester, _frieren, episode: 9);
    expect(find.text('Add episode 9'), findsOneWidget);
    expect(find.text('Jellyfin doesn\'t have episode 9'), findsOneWidget);
    await close(tester);
    expect(find.text('Play'), findsOneWidget);
  });

  testWidgets('without modules nothing speaks of them', (tester) async {
    await play(tester, _frieren);
    expect(find.text('Add videos'), findsOneWidget);
    expect(find.textContaining('module'), findsNothing);
    await close(tester);
  });

  testWidgets('says when a server doesn\'t answer', (tester) async {
    await addJellyfin();
    server.isOff = true;
    await play(tester, _frieren);
    expect(find.text('Jellyfin: The server is off'), findsOneWidget);
    await close(tester);
  });

  testWidgets('asks which show it is, and which season', (tester) async {
    await addJellyfin();
    library
      ..shows = [
        {'Id': 'a', 'Name': 'Honey', 'Type': 'Series'},
        {'Id': 'b', 'Name': 'Cutie Honey Universe', 'Type': 'Series'},
      ]
      ..episodes = {
        'b': [
          for (var season = 1; season <= 2; season++)
            for (var i = 1; i <= 3; i++)
              {
                'Id': 'b$season-$i',
                'IndexNumber': i,
                'ParentIndexNumber': season,
              },
        ],
      };
    final cutie = _show(3, 'Cutie Honey');
    await play(tester, cutie);
    expect(find.text('Play from'), findsOneWidget);
    await close(tester);
    expect(find.text('Play'), findsOneWidget);

    await play(tester, cutie);
    await tester.tap(find.text('Cutie Honey Universe'));
    await tester.pumpAndSettle();
    expect(find.text('Which season?'), findsOneWidget);
    await tester.tap(find.text('Season 2'));
    await tester.pumpAndSettle();
    expect(plays(1), findsOneWidget);
    expect(modules.sourceOf(3)!.listing.episodes[1]!.id, 'b2-1');

    // It isn't asked again.
    await play(tester, cutie);
    expect(plays(1), findsOneWidget);
  });

  testWidgets('a show can be looked for by another name', (tester) async {
    await addJellyfin();
    final journey = _show(4, 'The Long Journey');
    await play(tester, journey);
    // Nothing goes by that name, so there is nothing to ask.
    expect(find.text('Add videos'), findsOneWidget);
    await tester.tap(find.text('From a module'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing by that name. Try another one.'),
        findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'frieren');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Frieren: Beyond Journey\'s End'));
    await tester.pumpAndSettle();
    expect(plays(1), findsOneWidget);
  });

  testWidgets('signs in again and goes on', (tester) async {
    await addJellyfin();
    library.token = 'another';
    await play(tester, _frieren);
    expect(find.text('Sign in to Jellyfin'), findsOneWidget);
    await close(tester);
    expect(find.text('Play'), findsOneWidget);

    await play(tester, _frieren);
    await tester.enterText(find.byType(TextField).last, 'pass word');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(plays(1), findsOneWidget);
  });

  testWidgets('says what it waits for, and can be stopped', (tester) async {
    await addJellyfin();
    server.holds = Completer();
    await play(tester, _frieren, settles: false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Looking in Jellyfin…'), findsOneWidget);
    await tester.tapAt(const Offset(200, 60));
    await tester.pumpAndSettle();
    expect(find.text('Looking in Jellyfin…'), findsNothing);
    server.holds!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Play'), findsOneWidget);
  });
}

final _frieren = _show(1, 'Frieren: Beyond Journey\'s End');

BangumiItem _show(int id, String title) => BangumiItem(
      id: id,
      type: 2,
      name: title,
      nameCn: title,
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

class _Videos extends VideosController {
  _Videos() : super(DownloadRepository(), DownloadManager());

  List<int> own = [];

  @override
  List<ShowVideo> videosOf(int showId) => [
        for (final episode in own)
          ShowVideo(
            'own_$showId',
            DownloadEpisode(episode, '', 0, DownloadStatus.completed, 1, 0, 0,
                '', '', '', null, '', 0, ''),
          ),
      ];
}

class _Histories implements IHistoryRepository {
  History? _last;

  void watched(BangumiItem show, int episode, {required Duration position}) =>
      _last = History(show, episode, History.own, DateTime(2026), '', '')
        ..progresses[episode] =
            Progress(episode, 0, position.inMilliseconds);

  @override
  History? getHistory(int showId) => _last;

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
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getTemporaryPath() async => root;
}
