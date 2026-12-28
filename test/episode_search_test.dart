import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/pages/info/episode_section.dart';
import 'package:kazumi/services/show_details_service.dart';

const _episodes = [
  EpisodeInfo(number: 1, title: 'The Journey’s End'),
  EpisodeInfo(number: 2, title: 'Killing Magic'),
  EpisodeInfo(number: 3),
  EpisodeInfo(number: 12, title: 'A Real Hero'),
];

void main() {
  test('episodes are found by their name or their number', () {
    List<int> find(String text) =>
        [for (final episode in findEpisodes(_episodes, text)) episode.number];
    expect(find('  '), [1, 2, 3, 12]);
    expect(find('magic'), [2]);
    expect(find("hero real"), [12]);
    expect(find("journey's"), [1]);
    expect(find('1'), [1, 12]);
    expect(find('ep 02'), [2]);
    expect(find('Episode 3'), [3]);
    expect(find('nothing'), isEmpty);
  });

  testWidgets('the search opens beside the title and closes again',
      (tester) async {
    var played = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CustomScrollView(slivers: [
          SliverEpisodes(
            episodes: _episodes,
            history: null,
            playable: const {2},
            newestFirst: false,
            inset: 20,
            onPlay: (episode) => played = episode,
            onSort: () {},
            onAdd: () {},
          ),
        ]),
      ),
    ));
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byTooltip('Search episodes'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'kill');
    await tester.pump();
    expect(find.text('A Real Hero'), findsNothing);
    await tester.tap(find.text('Killing Magic'));
    expect(played, 2);
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();
    expect(find.text('No episode is called that'), findsOneWidget);
    await tester.tap(find.byTooltip('Close search'));
    await tester.pumpAndSettle();
    expect(find.text('A Real Hero'), findsOneWidget);
  });
}
