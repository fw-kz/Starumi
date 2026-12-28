import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/services/modules/module_models.dart';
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

  RemoteShowMatch found(String title, {int? year, String original = ''}) =>
      RemoteShowMatch(
        moduleId: 'own',
        moduleName: 'Own',
        showId: title,
        title: title,
        originalTitle: original,
        year: year,
      );

  /// Episodes a week apart from [first] on.
  List<RemoteEpisodeItem> season(int? season, Iterable<int> numbers,
          {String? first}) =>
      [
        for (final (i, number) in numbers.indexed)
          RemoteEpisodeItem(
            episodeId: 's${season}e$number',
            title: '',
            season: season,
            episodeNumber: number,
            aired: first == null
                ? null
                : DateTime.parse(first).add(Duration(days: 7 * i)),
          ),
      ];

  Iterable<int> to(int last, {int from = 1}) =>
      [for (var i = from; i <= last; i++) i];

  Map<int, String> ids(ModuleListing listing) => {
        for (final MapEntry(:key, :value) in listing.episodes.entries)
          key: value.episodeId,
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
      ['Attack on Titan', 'Shingeki no Kyojin', '進撃の巨人'],
    );
    expect(
      WantedShow(show('Demon Slayer: Kimetsu no Yaiba Entertainment District Arc'))
          .searches,
      [
        'Demon Slayer: Kimetsu no Yaiba Entertainment District Arc',
        'Demon Slayer',
      ],
    );
    // Too short to be of any help.
    expect(WantedShow(show('Re: Cutie Honey')).searches, ['Re: Cutie Honey']);
    expect(WantedShow(show('K')).searches, isEmpty);
  });

  group('a library with seasons', () {
    final library = [
      ...season(0, [1, 2]),
      ...season(1, to(25), first: '2013-04-07'),
      ...season(2, to(12), first: '2017-04-01'),
      ...season(3, to(12), first: '2018-07-23'),
      ...season(3, to(22, from: 13), first: '2019-04-29'),
    ];
    final series = found('Attack on Titan', year: 2013);

    test('has the first season', () {
      final listing = WantedShow(
        show('Attack on Titan', airDate: '2013-04-07', episodes: 25),
      ).listing(series, library);
      expect(listing.isSure, isTrue);
      expect(listing.episodes, hasLength(25));
      expect(listing.episodes[25]!.episodeId, 's1e25');
    });

    test('has a later one', () {
      final listing = WantedShow(
        show('Attack on Titan Season 2', airDate: '2017-04-01', episodes: 12),
      ).listing(series, library);
      expect(listing.isSure, isTrue);
      expect(ids(listing)[1], 's2e1');
      expect(listing.episodes, hasLength(12));
    });

    test('has the second half of one, by the day it began', () {
      final listing = WantedShow(
        show('Attack on Titan Season 3 Part 2',
            airDate: '2019-04-29', episodes: 10),
      ).listing(series, library);
      expect(listing.isSure, isTrue);
      expect(ids(listing)[1], 's3e13');
      expect(ids(listing)[10], 's3e22');
      expect(listing.episodes, hasLength(10));
    });

    test('is only sure of a half when the days are known', () {
      final half = show('Attack on Titan Season 3 Part 2', episodes: 10);
      final listing =
          WantedShow(half).listing(series, season(3, to(22)));
      expect(listing.isSure, isFalse);
      // A person who chooses the season gets it whole.
      expect(
        WantedShow(half).listing(series, season(3, to(22)), season: 3).episodes,
        hasLength(22),
      );
    });

    test('has a story with a name of its own', () {
      final listing = WantedShow(show(
        'Demon Slayer: Kimetsu no Yaiba Entertainment District Arc',
        airDate: '2021-12-05',
        episodes: 11,
      )).listing(found('Demon Slayer: Kimetsu no Yaiba', year: 2019), [
        ...season(1, to(26), first: '2019-04-06'),
        ...season(3, to(11), first: '2021-12-05'),
      ]);
      expect(listing.isSure, isTrue);
      expect(ids(listing)[11], 's3e11');
    });

    test('counts on when a show goes over several', () {
      final listing = WantedShow(show('One Piece', airDate: '1999-10-20'))
          .listing(found('One Piece', year: 1999), [
        ...season(1, to(8), first: '1999-10-20'),
        ...season(2, to(22), first: '1999-12-29'),
      ]);
      // How many there are isn't known, so only the season is certain.
      expect(listing.episodes, hasLength(8));

      final ended = WantedShow(show('One Piece',
              airDate: '1999-10-20', episodes: 30))
          .listing(found('One Piece', year: 1999), [
        ...season(1, to(8), first: '1999-10-20'),
        ...season(2, to(22), first: '1999-12-29'),
      ]);
      expect(ids(ended)[8], 's1e8');
      expect(ids(ended)[9], 's2e1');
      expect(ids(ended)[30], 's2e22');
    });
  });

  group('what TheTVDB says about each episode', () {
    List<EpisodeInfo> details(int count,
            {required int season, int from = 1, int overall = 0, String? first}) =>
        [
          for (var i = 0; i < count; i++)
            EpisodeInfo(
              number: i + 1,
              place: (season: season, number: from + i),
              overall: overall == 0 ? null : overall + i,
              airDate: first == null
                  ? null
                  : DateTime.parse(first).add(Duration(days: 7 * i)),
            ),
        ];

    test('comes before anything else', () {
      final listing = WantedShow(
        show('Spy x Family Cour 2', episodes: 13),
        episodes: details(13, season: 1, from: 13),
      ).listing(found('Spy x Family', year: 2022), season(1, to(25)));
      expect(ids(listing)[1], 's1e13');
      expect(ids(listing)[13], 's1e25');
    });

    test('helps with a library that counts everything as one season', () {
      final listing = WantedShow(
        show('Jujutsu Kaisen Season 2', airDate: '2023-07-06', episodes: 23),
        episodes: details(23, season: 2, overall: 25, first: '2023-07-06'),
      ).listing(found('Jujutsu Kaisen', year: 2020), [
        ...season(1, to(24), first: '2020-10-03'),
        ...season(1, to(47, from: 25), first: '2023-07-06'),
      ]);
      expect(listing.isSure, isTrue);
      expect(ids(listing)[1], 's1e25');
      expect(ids(listing)[23], 's1e47');
    });

    test('is left aside when the days are others', () {
      final listing = WantedShow(
        show('Show Season 2', airDate: '2021-01-10', episodes: 12),
        episodes: details(12, season: 1, first: '2021-01-10'),
      ).listing(found('Show', year: 2020), [
        ...season(1, to(12), first: '2020-01-10'),
        ...season(2, to(12), first: '2021-01-10'),
      ]);
      expect(ids(listing)[1], 's2e1');
    });
  });

  group('a library without days', () {
    test('goes by the season in the title', () {
      final library = [...season(1, to(12)), ...season(2, to(24, from: 13))];
      final second = WantedShow(show('Overlord II', episodes: 12))
          .listing(found('Overlord'), library);
      expect(second.isSure, isTrue);
      // The library counts on, AniList starts over.
      expect(ids(second)[1], 's2e13');
      expect(ids(second)[12], 's2e24');
    });

    test('may have a season as a show of its own', () {
      final listing = WantedShow(show('Overlord II', episodes: 12))
          .listing(found('Overlord II'), season(1, to(12)));
      expect(listing.isSure, isTrue);
      expect(ids(listing)[1], 's1e1');
    });

    test('may have no seasons at all', () {
      final listing = WantedShow(show('Frieren', episodes: 28))
          .listing(found('Frieren/'), season(null, to(3)));
      expect(listing.isSure, isTrue);
      expect(listing.episodes.keys, [1, 2, 3]);
      // They can't be the second season.
      expect(
        WantedShow(show('Frieren Season 2'))
            .listing(found('Frieren/'), season(null, to(3)))
            .episodes,
        isEmpty,
      );
    });
  });

  group('a folder', () {
    final first = WantedShow(show('Frieren: Beyond Journey\'s End',
        alias: ['Sousou no Frieren'], airDate: '2023-09-29', episodes: 28));
    final second = WantedShow(show('Frieren: Beyond Journey\'s End Season 2',
        alias: ['Sousou no Frieren 2nd Season'],
        airDate: '2026-01-16',
        episodes: 10));

    test('has more in its name than the show', () {
      for (final name in [
        '[Group] Sousou no Frieren [BD 1080p]',
        'Sousou no Frieren (01-28) (1080p) [Batch]',
        'Sousou no Frieren (2023)',
        'Sousou no Frieren S1',
        'Frieren - Beyond Journey\'s End',
      ]) {
        final listing = first.listing(found(name), season(null, to(28)));
        expect((listing.episodes.length, listing.isSure), (28, true),
            reason: name);
      }
      expect(first.fitOf(found('[Group] Something [1080p]')), Fit.other);
    });

    test('has a season of its own', () {
      for (final name in [
        '[Group] Sousou no Frieren S2 [1080p]',
        'Sousou no Frieren Season 2',
        'Sousou no Frieren II',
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
          'snulle29',
          reason: name,
        );
      }
      // The one of the first season has nothing of it.
      expect(
        second
            .listing(found('[Group] Sousou no Frieren'), season(null, to(28)))
            .episodes,
        isEmpty,
      );
    });

    test('is the one that somebody says it is', () {
      final folder = found('Frieren 2026');
      expect(second.listing(folder, season(null, to(10))).episodes, isEmpty);
      final chosen =
          second.listing(folder, season(null, to(10)), isChosen: true);
      expect((chosen.episodes.length, chosen.isClear), (10, true));
      // Where there are seasons, being chosen doesn't say which of them it is.
      expect(
        second.listing(folder, season(1, to(28)), isChosen: true).episodes,
        isEmpty,
      );
    });

    test('keeps the brackets that belong to the show', () {
      final star = WantedShow(show('[Oshi No Ko]', episodes: 11));
      expect(star.fitOf(found('[Oshi No Ko]')), Fit.same);
      expect(star.fitOf(found('[Group] Oshi no Ko [1080p]')), Fit.same);
      expect(
        WantedShow(show('[Oshi No Ko] Season 2'))
            .fitOf(found('[Group] [Oshi no Ko] S2')),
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

  test('isn\'t taken in by a show of the same name', () {
    final wanted =
        WantedShow(show('Fruits Basket', airDate: '2019-04-06', episodes: 25));
    expect(
      wanted.listing(found('Fruits Basket', year: 2001), season(1, to(26))).isSure,
      isFalse,
    );
    expect(
      wanted.listing(found('Fruits Basket', year: 2019), season(1, to(25))).isSure,
      isTrue,
    );
    expect(
      wanted.listing(found('Fruits'), season(1, to(25))).isSure,
      isFalse,
    );
    expect(
      wanted.listing(found('Something else'), season(1, to(25))).isSure,
      isFalse,
    );
  });

  test('knows a show by any of its names', () {
    final wanted = WantedShow(show(
      'Your Lie in April',
      native: '四月は君の嘘',
      alias: ['Shigatsu wa Kimi no Uso'],
    ));
    expect(wanted.fitOf(found('Shigatsu wa Kimi no Uso')), Fit.same);
    expect(wanted.fitOf(found('四月は君の嘘')), Fit.same);
    expect(wanted.fitOf(found('Bugie', original: '四月は君の嘘')), Fit.same);
    expect(wanted.fitOf(found('Your Lie in April Specials')), Fit.part);
    expect(wanted.fitOf(found('April')), Fit.other);
  });

  test('keeps films and series apart', () {
    const episode = RemoteEpisodeItem(
        episodeId: 'Your Name', title: '', episodeNumber: 1);
    final film = WantedShow(show('Your Name.',
        airDate: '2016-08-26', episodes: 1, format: 'MOVIE'));
    expect(film.mayBeFilm, isTrue);
    expect(film.listing(found('Your Name', year: 2016), [episode]).isSure,
        isTrue);
    expect(film.listing(found('Your Name', year: 2016), season(1, [1])).isSure,
        isFalse);
    final series = WantedShow(show('Your Name.', airDate: '2016-08-26'));
    expect(series.mayBeFilm, isFalse);
    expect(series.listing(found('Your Name', year: 2016), [episode]).isSure,
        isFalse);
  });

  test('counts episodes that have no number', () {
    RemoteEpisodeItem episode(String id, [int? number]) => RemoteEpisodeItem(
        episodeId: id, title: '', episodeNumber: number);
    expect(
      numbered([episode('a'), episode('b')])
          .map((episode) => (episode.episodeId, episode.episodeNumber)),
      [('a', 1), ('b', 2)],
    );
    // Where some have one, the others are something else.
    expect(numbered([episode('a', 5), episode('extra')]).single.episodeId, 'a');
  });
}
