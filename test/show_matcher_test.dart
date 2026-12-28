import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/services/modules/module_client.dart';
import 'package:kazumi/services/modules/show_matcher.dart';
import 'package:kazumi/services/show_details_service.dart';

void main() {
  /// The way AniList describes a show.
  BangumiItem show(
    String title, {
    String native = '',
    List<String> alias = const [],
    String airDate = '',
    int? episodes,
    String format = 'TV',
  }) =>
      BangumiItem(
        id: 1,
        type: 2,
        name: native.isEmpty ? title : native,
        nameCn: title,
        summary: '',
        airDate: airDate,
        airWeekday: 0,
        rank: 0,
        images: {'format': format},
        tags: [],
        alias: alias,
        ratingScore: 0,
        votes: 0,
        votesCount: [],
        info: episodes == null ? '' : '$episodes episodes',
      );

  ModuleShow found(String title, {int? year}) =>
      ModuleShow(id: title, title: title, firstYear: year);

  List<ModuleEpisode> season(int? season, Iterable<int> numbers) => [
        for (final number in numbers)
          ModuleEpisode(
            id: '${season == null ? '' : 's$season'}e$number',
            number: number,
            season: season,
          ),
      ];

  /// What TheTVDB says about [count] episodes.
  List<EpisodeInfo> details(int count,
          {required int season, int from = 1, int? overall}) =>
      [
        for (var i = 0; i < count; i++)
          EpisodeInfo(
            number: i + 1,
            place: (season: season, number: from + i),
            overall: overall == null ? null : overall + i,
          ),
      ];

  Iterable<int> to(int last, {int from = 1}) =>
      [for (var i = from; i <= last; i++) i];

  Map<int, String> ids(ModuleListing listing) => {
        for (final MapEntry(:key, :value) in listing.episodes.entries)
          key: value.id,
      };

  group('a name', () {
    test('says which season it is', () {
      (String, int?, bool) read(String title) {
        final name = ShowName(title);
        return (name.base, name.season, name.isLater);
      }

      expect(read('Attack on Titan Season 2'), ('attack on titan', 2, true));
      expect(read('My Hero Academia 3rd Season'),
          ('my hero academia', 3, true));
      expect(read('Overlord IV'), ('overlord', 4, true));
      expect(read('Mob Psycho 100 II'), ('mob psycho 100', 2, true));
      expect(read('Attack on Titan Season 3 Part 2'),
          ('attack on titan', 3, true));
      expect(read('Attack on Titan Final Season'),
          ('attack on titan', null, true));
      expect(read('呪術廻戦 第2期'), ('呪術廻戦', 2, true));
      expect(read('Fruits Basket (2019)'), ('fruits basket', null, false));
    });

    test('has numbers that are part of it', () {
      for (final title in [
        'Mob Psycho 100', 'Ranma 1/2', 'Zom 100', 'Steins;Gate 0', //
        'Cyberpunk: Edgerunners', '86 Eighty-Six', 'K', 'X',
      ]) {
        expect(ShowName(title).isLater, isFalse, reason: title);
      }
    });

    test('is compared without what people write differently', () {
      expect(ShowName('KONOSUBA -God\'s blessing on this wonderful world!').whole,
          ShowName('Konosuba: Gods Blessing on This Wonderful World').whole);
      expect(ShowName('Romeo & Juliet').whole, ShowName('Romeo and Juliet').whole);
    });
  });

  test('looks for the series, then for its other names', () {
    expect(
      WantedShow(show(
        'Attack on Titan Season 3 Part 2',
        native: '進撃の巨人 Season3 Part.2',
        alias: ['Shingeki no Kyojin Season 3 Part 2', '進撃の巨人', 'AoT 3'],
      )).searches,
      [
        'Attack on Titan',
        'Shingeki no Kyojin',
        // For a site that only shows the first few of the series.
        'Attack on Titan Season 3 Part 2',
        '進撃の巨人',
      ],
    );
    expect(
      WantedShow(show('Demon Slayer: Kimetsu no Yaiba Entertainment District Arc'))
          .searches,
      [
        'Demon Slayer: Kimetsu no Yaiba Entertainment District Arc',
        'Demon Slayer',
      ],
    );
    // AniList has its own signs, and the Japanese title finds the least.
    expect(
      WantedShow(show(
        'Frieren: Beyond Journey’s End',
        native: '葬送のフリーレン',
        alias: ['Sousou no Frieren'],
      )).searches,
      [
        'Frieren: Beyond Journey\'s End',
        'Sousou no Frieren',
        'Frieren',
        '葬送のフリーレン',
      ],
    );
    // Too short to be of any help.
    expect(WantedShow(show('Re: Cutie Honey')).searches, ['Re: Cutie Honey']);
    expect(WantedShow(show('K')).searches, isEmpty);
  });

  group('a site with a list for each season', () {
    final first = WantedShow(show('Frieren: Beyond Journey\'s End',
        alias: ['Sousou no Frieren'], airDate: '2023-09-29', episodes: 28));
    final second = WantedShow(show('Frieren: Beyond Journey\'s End Season 2',
        alias: ['Sousou no Frieren 2nd Season'],
        airDate: '2026-01-16',
        episodes: 10));

    test('writes more behind a title than the title', () {
      for (final name in [
        'Sousou no Frieren',
        'Sousou no Frieren (2023)',
        'Sousou no Frieren (TV)',
        'Sousou no Frieren (Sub)',
        'Sousou no Frieren (Dub)',
        'Sousou no Frieren (Uncensored)',
        'Sousou no Frieren S1',
        'Frieren - Beyond Journey\'s End',
      ]) {
        final listing = first.listing(found(name), season(null, to(28)));
        expect((listing.episodes.length, listing.isSure), (28, true),
            reason: name);
      }
      expect(first.fitOf(found('Something (Dub)')), Fit.other);
      expect(first.fitOf(found('Sousou no Frieren (OVA)')), Fit.part);
    });

    test('has a later one under a name of its own', () {
      for (final name in [
        'Sousou no Frieren S2',
        'Sousou no Frieren Season 2 (Dub)',
        'Sousou no Frieren II',
        'Frieren: Beyond Journey\'s End 2nd Season',
      ]) {
        final listing = second.listing(found(name), season(null, to(10)));
        expect((listing.episodes.length, listing.isSure), (10, true),
            reason: name);
        expect(first.listing(found(name), season(null, to(10))).isSure, isFalse,
            reason: name);
        // Many count on from the season before.
        expect(
          ids(second.listing(
              found(name), season(null, to(38, from: 29))))[1],
          'e29',
          reason: name,
        );
      }
      // The first one has nothing of it.
      expect(
        second
            .listing(found('Sousou no Frieren'), season(null, to(28)))
            .episodes,
        isEmpty,
      );
    });

    test('is behind, or has a little more', () {
      expect(first.listing(found('Sousou no Frieren'), season(null, to(5)))
          .episodes.keys, to(5));
      expect(first.listing(found('Sousou no Frieren'), season(null, to(29)))
          .episodes.keys, to(29));
      // It goes on with what comes after.
      expect(first.listing(found('Sousou no Frieren'), season(null, to(38)))
          .episodes.keys, to(28));
    });

    test('is the one that somebody says it is', () {
      final list = found('Frieren 2026');
      expect(second.listing(list, season(null, to(10))).episodes, isEmpty);
      final chosen =
          second.listing(list, season(null, to(10)), isChosen: true);
      expect((chosen.episodes.length, chosen.isClear), (10, true));
      // Where there are seasons, being chosen doesn't say which of them it is.
      expect(
        second.listing(list, season(1, to(28)), isChosen: true).episodes,
        isEmpty,
      );
    });

    test('keeps the brackets that belong to the show', () {
      final star = WantedShow(show('[Oshi No Ko]', episodes: 11));
      expect(star.fitOf(found('[Oshi No Ko]')), Fit.same);
      expect(star.fitOf(found('Oshi no Ko (TV)')), Fit.same);
      expect(
        WantedShow(show('[Oshi No Ko] Season 2'))
            .fitOf(found('[Oshi no Ko] S2')),
        Fit.same,
      );
    });

    test('says when the show came out', () {
      final hunter =
          WantedShow(show('Hunter x Hunter (2011)', airDate: '2011-10-02'));
      expect(
        hunter
            .listing(found('Hunter x Hunter (2011)'), season(null, to(148)))
            .isSure,
        isTrue,
      );
      expect(
        hunter
            .listing(found('Hunter x Hunter (1999)'), season(null, to(62)))
            .isSure,
        isFalse,
      );
    });
  });

  group('a site with all seasons in one place', () {
    final all = [
      ...season(0, [1, 2]),
      ...season(1, to(25)),
      ...season(2, to(12)),
      ...season(3, to(22)),
    ];
    final series = found('Attack on Titan', year: 2013);

    test('has the first', () {
      final listing = WantedShow(
        show('Attack on Titan', airDate: '2013-04-07', episodes: 25),
      ).listing(series, all);
      expect(listing.isSure, isTrue);
      expect(listing.episodes, hasLength(25));
      expect(listing.episodes[25]!.id, 's1e25');
    });

    test('has a later one', () {
      final listing = WantedShow(
        show('Attack on Titan Season 2', airDate: '2017-04-01', episodes: 12),
      ).listing(series, all);
      expect(listing.isSure, isTrue);
      expect(ids(listing)[1], 's2e1');
      expect(listing.episodes, hasLength(12));
    });

    test('has half of one, if TheTVDB knows which', () {
      final half = show('Attack on Titan Season 3 Part 2',
          airDate: '2019-04-29', episodes: 10);
      final listing =
          WantedShow(half, episodes: details(10, season: 3, from: 13))
              .listing(series, all);
      expect(listing.isSure, isTrue);
      expect(ids(listing)[1], 's3e13');
      expect(ids(listing)[10], 's3e22');
      expect(listing.episodes, hasLength(10));

      // Without that there is a doubt, and a person gets the whole season.
      expect(WantedShow(half).listing(series, all).isSure, isFalse);
      expect(
        ids(WantedShow(show('Attack on Titan Season 3 Part 2'))
            .listing(series, all, season: 3)),
        hasLength(22),
      );
    });

    test('has a story with a name of its own', () {
      final arc = show(
        'Demon Slayer: Kimetsu no Yaiba Entertainment District Arc',
        airDate: '2021-12-05',
        episodes: 11,
      );
      final listing = WantedShow(arc, episodes: details(11, season: 3))
          .listing(found('Demon Slayer: Kimetsu no Yaiba', year: 2019),
              [...season(1, to(26)), ...season(3, to(11))]);
      expect(ids(listing)[11], 's3e11');
      expect(listing.isClear, isTrue);
      // Its name alone could also be that of something else.
      expect(listing.isSure, isFalse);
    });

    test('is asked for the season when that isn\'t clear', () {
      final listing = WantedShow(show('Attack on Titan Final Season'))
          .listing(series, all, isChosen: true);
      expect((listing.episodes.isEmpty, listing.isClear), (true, false));
    });

    test('may count on from season to season', () {
      final second = WantedShow(show('Overlord II', episodes: 12)).listing(
          found('Overlord'),
          [...season(1, to(12)), ...season(2, to(24, from: 13))]);
      expect(second.isSure, isTrue);
      expect(ids(second)[1], 's2e13');
      expect(ids(second)[12], 's2e24');
    });
  });

  group('a site that counts all seasons as one', () {
    test('is read with what TheTVDB says', () {
      final listing = WantedShow(
        show('Jujutsu Kaisen Season 2', airDate: '2023-07-06', episodes: 23),
        episodes: details(23, season: 2, overall: 25),
      ).listing(found('Jujutsu Kaisen', year: 2020), season(null, to(47)));
      expect(listing.isSure, isTrue);
      expect(ids(listing)[1], 'e25');
      expect(ids(listing)[23], 'e47');
    });

    test('can be a long one', () {
      final listing = WantedShow(show('One Piece', airDate: '1999-10-20'),
              episodes: details(1100, season: 1, overall: 1))
          .listing(found('One Piece', year: 1999), season(null, to(1122)));
      expect(listing.isSure, isTrue);
      expect(listing.episodes, hasLength(1122));
      expect(ids(listing)[1122], 'e1122');
    });

    test('isn\'t trusted when it only has the first', () {
      final listing = WantedShow(
        show('Jujutsu Kaisen Season 2', airDate: '2023-07-06', episodes: 23),
        episodes: details(23, season: 2, overall: 25),
      ).listing(found('Jujutsu Kaisen', year: 2020), season(null, to(26)));
      expect((listing.episodes.isEmpty, listing.isSure), (true, false));
    });
  });

  test('isn\'t taken in by a show of the same name', () {
    final wanted =
        WantedShow(show('Fruits Basket', airDate: '2019-04-06', episodes: 25));
    expect(
      wanted.listing(found('Fruits Basket', year: 2001), season(null, to(26))).isSure,
      isFalse,
    );
    expect(
      wanted.listing(found('Fruits Basket', year: 2019), season(null, to(25))).isSure,
      isTrue,
    );
    for (final other in ['Fruits', 'Something else']) {
      expect(wanted.listing(found(other), season(null, to(25))).isSure, isFalse,
          reason: other);
    }
  });

  test('prefers the one that was meant, and the original sound', () {
    final wanted = WantedShow(show('Fruits Basket Season 2',
        airDate: '2020-04-07', alias: ['Fruits Basket 2nd Season']));
    final shows = [
      found('Fruits'),
      found('Fruits Basket'),
      found('Fruits Basket Season 2 (Dub)'),
      found('Fruits Basket Season 2'),
      found('Fruits Basket', year: 2024),
    ]..sort((a, b) => wanted.rankOf(a).compareTo(wanted.rankOf(b)));
    expect(shows.map((show) => (show.title, show.year)), [
      ('Fruits Basket Season 2', null),
      ('Fruits Basket Season 2 (Dub)', null),
      ('Fruits Basket', null),
      ('Fruits Basket', 2024),
      ('Fruits', null),
    ]);
  });

  test('knows a show by any of its names', () {
    final wanted = WantedShow(show(
      'Your Lie in April',
      native: '四月は君の嘘',
      alias: ['Shigatsu wa Kimi no Uso'],
    ));
    expect(wanted.fitOf(found('Shigatsu wa Kimi no Uso')), Fit.same);
    expect(wanted.fitOf(found('四月は君の嘘')), Fit.same);
    expect(wanted.fitOf(found('Your Lie in April Specials')), Fit.part);
    expect(wanted.fitOf(found('April')), Fit.other);
  });

  test('keeps films and series apart', () {
    final film = WantedShow(show('Your Name.',
        airDate: '2016-08-26', episodes: 1, format: 'MOVIE'));
    // A site gives it whichever number it likes.
    final listing =
        film.listing(found('Your Name', year: 2016), season(null, [0]));
    expect(listing.isSure, isTrue);
    expect(listing.episodes.keys, [1]);
    expect(film.listing(found('Your Name'), season(null, to(12))).isSure,
        isFalse);
  });

  test('what was found can be kept', () {
    final listing = WantedShow(show('Frieren'))
        .listing(found('Frieren', year: 2023), season(1, to(2)));
    final again =
        ModuleListing.fromJson(jsonDecode(jsonEncode(listing.toJson())))!;
    expect((again.show.id, again.show.year), ('Frieren', 2023));
    expect(ids(again), {1: 's1e1', 2: 's1e2'});
    expect(ModuleListing.fromJson({'show': 5}), isNull);
  });
}
