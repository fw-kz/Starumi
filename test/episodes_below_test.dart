import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/pages/video/episodes_below.dart';
import 'package:kazumi/pages/videos/playable_episode.dart';
import 'package:kazumi/services/show_details_service.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

void main() {
  late Directory directory;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    directory = await Directory.systemTemp.createTemp('starumi_below_');
    PathProviderPlatform.instance = _Paths(directory.path);
    Hive.init(directory.path);
    await GStorage.init();
  });
  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  const names = {1: 'The Start', 2: 'A New Life', 3: 'My Wife'};

  Future<List<Object>> open(WidgetTester tester,
      {int count = 12, int playing = 2}) async {
    final chosen = <Object>[];
    tester.view
      ..physicalSize = const Size(402, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: EpisodesBelow(
          title: 'A show',
          episodes: [for (var i = 1; i <= count; i++) PlayableEpisode(i)],
          details: {
            for (var i = 1; i <= 3; i++)
              i: EpisodeInfo(
                number: i,
                title: names[i],
                overview: i == 2 ? 'They move in together.' : null,
                length: const Duration(minutes: 24),
                airDate: DateTime(2026, 1, 8, 12),
              ),
          },
          nameOf: (episode) => names[episode] ?? '',
          watchedOf: (episode) => Duration(minutes: episode == 1 ? 23 : 0),
          playing: playing,
          onSelected: chosen.add,
          onAdd: () => chosen.add('add'),
        ),
      ),
    ));
    return chosen;
  }

  testWidgets('says what plays and leads on to the next', (tester) async {
    final chosen = await open(tester);
    expect(find.text('Episode 2  ·  24 min  ·  8 Jan 2026'), findsOneWidget);
    expect(find.text('They move in together.'), findsOneWidget);
    expect(find.text('Playing  ·  Episode 2  ·  24 min'), findsOneWidget);
    expect(find.text('Episode 1  ·  24 min  ·  Watched'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.tap(find.text('Episode 5'));
    await tester.tap(find.byTooltip('Add videos'));
    expect(chosen, [3, 5, 'add']);
  });

  testWidgets('the last episode has none after it', (tester) async {
    await open(tester, count: 3, playing: 3);
    expect(find.text('Next'), findsNothing);
  });

  testWidgets('an episode can be looked for, among all of them',
      (tester) async {
    final chosen = await open(tester, count: 120);
    expect(find.text('Episode 118'), findsNothing);
    await tester.tap(find.byTooltip('Search episodes'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '118');
    await tester.pump();
    await tester.tap(find.text('Episode 118'));
    expect(chosen, [118]);
  });
}

class _Paths extends PathProviderPlatform {
  _Paths(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}
