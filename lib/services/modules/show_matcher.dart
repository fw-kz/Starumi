/// Finds a show of AniList among what a module has.
///
/// AniList has an entry for each season, and often one for each half of it.
/// Many sites do the same, and others have one show with seasons in it.
library;

import 'dart:math' as math;

import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/services/modules/module_client.dart';
import 'package:kazumi/services/show_details_service.dart';

/// The name of a show and what it says about the season.
class ShowName {
  const ShowName._(this.whole, this.base, this.season,
      {required this.isLater, required this.isPart});

  factory ShowName(String text) {
    var rest = text.toLowerCase().replaceFirst(_yearAtEnd, '').trim();
    final whole = _plain(rest);
    int? season;
    var isLater = false, isPart = false;
    for (final pattern in _seasons) {
      final match = pattern.firstMatch(rest);
      if (match == null) continue;
      season ??= _count(match.group(1)!);
      isLater = true;
      rest = rest.replaceRange(match.start, match.end, ' ');
    }
    for (final pattern in _parts) {
      if (!pattern.hasMatch(rest)) continue;
      isLater = isPart = true;
      rest = rest.replaceFirst(pattern, ' ');
    }
    if (season == null) {
      if (_countAtEnd.firstMatch(rest) case final match?) {
        season = _count(match.group(1) ?? match.group(2)!);
        isLater = true;
        rest = rest.substring(0, match.start);
      }
    }
    final base = _plain(rest);
    return ShowName._(whole, base.isEmpty ? whole : base, season,
        isLater: isLater, isPart: isPart);
  }

  /// Letters and digits only, so that it can be compared.
  final String whole;

  /// The same without what is said about a season.
  final String base;
  final int? season;

  /// Whether it says that something came before, such as "Final Season".
  final bool isLater;

  /// Whether it is only part of a season, or the last one of nobody knows how
  /// many.
  final bool isPart;

  static final _yearAtEnd = RegExp(r'\s*\((?:19|20)\d{2}\)\s*$');

  static final _seasons = [
    RegExp(r'\b(\d{1,2})(?:st|nd|rd|th)\s+season\b'),
    RegExp(r'\b(second|third|fourth|fifth|sixth)\s+season\b'),
    RegExp(r'\bseason\s*(\d{1,2}|[ivx]+)\b'),
    RegExp(r'\bs(\d{1,2})$'),
    RegExp(r'第?\s*([0-9０-９一二三四五六七八九十]+)\s*期'),
  ];

  static final _parts = [
    RegExp(r'\b(?:the\s+)?final\s+season\b'),
    RegExp(r'\b(?:part|cour)\s*\.?\s*(?:\d{1,2}|[ivx]+|one|two|three)\b'),
    RegExp(r'\b\d(?:st|nd|rd|th)\s+(?:part|cour)\b'),
    RegExp(r'\b(?:second|third)\s+(?:part|cour)\b'),
  ];

  /// "Overlord IV" and "Kaiji 2", but not "Ranma 1/2" or "Mob Psycho 100".
  static final _countAtEnd = RegExp(
      r'\s+(ii|iii|iv|v|vi|vii|viii)\s*$|(?<=[^\s\d/])\s+([2-9])\s*$');

  static const _words = {
    'second': 2, 'third': 3, 'fourth': 4, 'fifth': 5, 'sixth': 6, //
    'i': 1, 'ii': 2, 'iii': 3, 'iv': 4, 'v': 5, 'vi': 6, 'vii': 7, 'viii': 8,
    'ix': 9, 'x': 10,
    '一': 1, '二': 2, '三': 3, '四': 4, '五': 5, '六': 6, '七': 7, '八': 8,
    '九': 9, '十': 10,
  };

  static int? _count(String text) =>
      _words[text] ??
      int.tryParse(String.fromCharCodes([
        // Digits as wide as a Japanese letter.
        for (final unit in text.codeUnits)
          unit >= 0xff10 && unit <= 0xff19 ? unit - 0xff10 + 0x30 : unit,
      ]));

  static final _apostrophes = RegExp('[\'’‘`]');
  static final _others = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  static String _plain(String text) => text
      .toLowerCase()
      .replaceAll('&', ' and ')
      .replaceAll(_apostrophes, '')
      .replaceAll(_others, ' ')
      .trim();
}

/// How well something that a module has found fits a show.
enum Fit {
  /// It has the name of the show, or of the first season of it.
  same,

  /// One of the names is the beginning of the other.
  part,

  /// The module found it, but it goes by another name.
  other,
}

/// What a show is called and when it came out, ready to be compared.
class WantedShow {
  WantedShow(this.show, {List<EpisodeInfo> episodes = const []})
      : details = [
          for (final episode in episodes)
            if (episode.airDate != null || episode.place != null) episode,
        ],
        _names = [
          for (final name in {show.title, show.name, ...show.alias})
            if (name.trim().isNotEmpty) ShowName(name),
        ];

  final BangumiItem show;

  /// What is known about each of its episodes.
  final List<EpisodeInfo> details;
  final List<ShowName> _names;

  int? get count => show.episodeCount;

  /// "Unknown" is a year and no day.
  DateTime? get start => DateTime.tryParse(show.airDate);
  int? get year => start?.year;

  /// Null when AniList doesn't say what it is.
  bool? get isFilm => switch (show.images['format'] ?? '') {
        '' => null,
        final format => format == 'MOVIE',
      };

  /// Sites often keep those with the show they belong to, as season 0.
  bool get _mayBeSpecial => const {'OVA', 'ONA', 'SPECIAL', 'TV_SHORT'}
      .contains(show.images['format']);

  /// The name shown in the app comes first, then the Japanese ones. Others that
  /// people have collected may be about the whole series.
  Iterable<ShowName> get _mainNames => _names.take(3);

  /// The season it is, 1 when nothing speaks of another one. Null when it is a
  /// later one without a number.
  int? get season =>
      _mainNames.map((name) => name.season).nonNulls.firstOrNull ??
      (isLater ? null : 1);

  /// Whether something of it came before.
  bool get isLater => _mainNames.any((name) => name.isLater);

  /// Whether its name leaves open where in the list of episodes it begins.
  bool get isPart => _mainNames.any((name) => name.isPart);

  /// What to look for, the most promising first. A site rarely finds more than
  /// what has all the words.
  List<String> get searches {
    final titles = [
      show.title,
      // The one in Latin letters, if the title is English.
      ...show.alias.take(1),
      show.name,
    ];
    final found = <String, String>{};
    void add(String text) {
      final key = ShowName(text).whole;
      // Sites compare the signs as well, and most write the plain ones.
      final plain = text.trim().replaceAll(_curly, '\'').replaceAll(_quotes, '"');
      if (key.length >= 2) found.putIfAbsent(key, () => plain);
    }

    for (final title in titles.take(2)) {
      add(_withoutSeason(title));
    }
    // Sites that only show a few may leave out the season that is meant.
    if (isLater) add(show.title);
    final start = titles.first.split(RegExp(r':\s|\s[-–—~]')).first;
    if (start.trim().length >= 4) add(_withoutSeason(start));
    add(_withoutSeason(show.name));
    return found.values.take(4).toList();
  }

  static final _curly = RegExp('[‘’`´]');
  static final _quotes = RegExp('[“”„]');

  static String _withoutSeason(String title) {
    var text = title;
    for (final pattern in [
      ...ShowName._seasons,
      ...ShowName._parts,
      ShowName._countAtEnd,
    ]) {
      final match = pattern.firstMatch(text.toLowerCase());
      // What comes after a season is the name of its half or its story.
      if (match != null && match.start > 0) {
        text = text.substring(0, match.start);
      }
    }
    return text.replaceFirst(RegExp(r'[\s:\-–—,(]+$'), '');
  }

  Fit fitOf(ModuleShow found) {
    var best = Fit.other;
    for (final name in _namesOf(found)) {
      for (final wanted in _names) {
        final fit = _compare(wanted, name);
        if (fit.index < best.index) best = fit;
      }
    }
    return best;
  }

  static List<ShowName> _namesOf(ModuleShow found) => [
        for (final title in {
          found.title,
          found.name,
          found.name.replaceAll(_tags, ' '),
        })
          if (title.trim().isNotEmpty) ShowName(title),
      ];

  /// What a site writes behind a title to say more about the videos.
  static final _tags = RegExp(
    r'[\[(][^\])]*\b(?:\d{3,4}p|bd|blu-?ray|web|dvd|tv|sub|subbed|subtitled|'
    r'uncensored|uncut|dual[ -]audio|\d+\s*[-~]\s*\d+)\b[^\])]*[\])]',
    caseSensitive: false,
  );

  static Fit _compare(ShowName wanted, ShowName found) {
    if (wanted.whole.isEmpty || found.whole.isEmpty) return Fit.other;
    if (wanted.whole == found.whole) return Fit.same;
    if (!found.isLater && wanted.base == found.whole) return Fit.same;
    if (_isSameSeason(wanted, found)) return Fit.same;
    return '${wanted.whole} '.startsWith('${found.whole} ') ||
            '${found.whole} '.startsWith('${wanted.whole} ')
        ? Fit.part
        : Fit.other;
  }

  /// "Show S2" is what others call "Show 2nd Season", and "Show S1" is just
  /// "Show".
  static bool _isSameSeason(ShowName wanted, ShowName found) {
    int? seasonOf(ShowName name) => name.season ?? (name.isLater ? null : 1);
    return wanted.base == found.base &&
        seasonOf(wanted) != null &&
        seasonOf(wanted) == seasonOf(found) &&
        !wanted.isPart &&
        !found.isPart;
  }

  /// Whether [found] is this very season, and not the series it belongs to.
  bool _isSeasonItself(ModuleShow found) =>
      isLater &&
      _namesOf(found).any((name) =>
          name.isLater &&
          _names.any((wanted) =>
              wanted.whole == name.whole || _isSameSeason(wanted, name)));

  /// Whether the years speak against it. A series has the year of its first
  /// season.
  bool isAnotherYear(ModuleShow found) {
    final (wanted, other) = (year, found.year);
    if (wanted == null || other == null) return false;
    return isLater && !_isSeasonItself(found)
        ? other > wanted
        : (other - wanted).abs() > 1;
  }

  /// The smaller, the more likely it is that [found] is this very show.
  int rankOf(ModuleShow found) =>
      fitOf(found).index * 8 +
      (isAnotherYear(found) ? 4 : 0) +
      (isLater && !_isSeasonItself(found) ? 2 : 0) +
      (found.isDub ? 1 : 0);

  /// Which of [episodes], those of [found], belong to this show. With
  /// [isChosen] somebody has said that it is the one, and with [season] which
  /// season of it.
  ModuleListing listing(
    ModuleShow found,
    List<ModuleEpisode> episodes, {
    bool isChosen = false,
    int? season,
  }) {
    final fit = fitOf(found);
    // A film is a list of one, whichever number that has.
    if (isFilm == true && episodes.length == 1) {
      return ModuleListing(
        show: found,
        episodes: {1: episodes.single},
        isClear: true,
        isSure: fit == Fit.same && !isAnotherYear(found),
      );
    }
    final isItself = _isSeasonItself(found);
    final (:byNumber, :isWhole) = _EpisodeMatcher(
      this,
      [
        for (final episode in episodes)
          if (season == null ? episode.season != 0 : episode.season == season)
            episode,
      ],
      isItself: isItself || season != null,
      isChosen: isChosen,
      isLater: isLater || (season ?? 1) > 1,
    ).match();
    return ModuleListing(
      show: found,
      season: season,
      episodes: byNumber,
      isClear: isWhole ||
          {
                for (final episode in episodes)
                  if (episode.season != 0 || _mayBeSpecial) episode.season,
              }.length <
              2,
      isSure: byNumber.isNotEmpty &&
          isFilm != true &&
          fit == Fit.same &&
          !isAnotherYear(found) &&
          (isItself || isWhole || !isPart),
    );
  }
}

/// What a module has of a show: its episodes by the numbers AniList gives them.
class ModuleListing {
  const ModuleListing({
    required this.show,
    required this.episodes,
    this.season,
    this.isClear = false,
    this.isSure = false,
  });

  /// Null for what was stored in a way that can't be read any more.
  static ModuleListing? fromJson(Object? json) {
    if (json is! Map) return null;
    final show = ModuleShow.fromJson(json['show']);
    final episodes = json['episodes'];
    if (show == null || episodes is! List) return null;
    return ModuleListing(
      show: show,
      season: json['season'] is int ? json['season'] as int : null,
      isSure: json['sure'] == true,
      episodes: {
        for (final entry in episodes.whereType<Map>())
          if ((entry['at'], ModuleEpisode.fromJson(entry))
              case (final int number, final episode?))
            number: episode,
      },
    );
  }

  final ModuleShow show;

  /// Only when somebody has chosen it.
  final int? season;
  final Map<int, ModuleEpisode> episodes;

  /// Whether there is no need to ask which season of [show] it is.
  final bool isClear;

  /// Whether there is no need to ask if [show] is the right one.
  final bool isSure;

  Map<String, dynamic> toJson() => {
        'show': show.toJson(),
        'season': ?season,
        if (isSure) 'sure': true,
        'episodes': [
          for (final MapEntry(:key, :value) in episodes.entries)
            {'at': key, ...value.toJson()},
        ],
      };
}

/// Finds the episodes of a show among those of a site, whichever way the site
/// counts them.
class _EpisodeMatcher {
  _EpisodeMatcher(
    this.wanted,
    this.episodes, {
    required this.isItself,
    required this.isChosen,
    required this.isLater,
  });

  final WantedShow wanted;

  /// Without the specials.
  final List<ModuleEpisode> episodes;

  /// Whether they are those of this very season.
  final bool isItself;

  /// Whether somebody has said that the show is in here.
  final bool isChosen;
  final bool isLater;

  /// It is whole when every episode that is known of the show is there.
  ({Map<int, ModuleEpisode> byNumber, bool isWhole}) match() {
    final seasons = {for (final episode in episodes) episode.season};
    if (seasons.length == 1 && (isItself || !isLater)) {
      return (byNumber: _counted(episodes), isWhole: false);
    }
    // TheTVDB knows where each episode is among the seasons, and which one it
    // is when all of them are counted as one.
    final hasSeasons = seasons.any((season) => season != null);
    final placed = hasSeasons
        ? _placed((info) => switch (info.place) {
              (:final season, :final number) => (season, number),
              null => null,
            })
        : _placed((info) => switch (info.overall) {
              final number? => (null, number),
              null => null,
            });
    // A few that fit by chance would be the wrong ones. A site can be behind.
    if (placed.isNotEmpty && placed.length * 2 >= wanted.details.length) {
      return (
        byNumber: placed,
        isWhole: placed.length == wanted.details.length,
      );
    }
    return (
      byNumber: _counted([
        for (final episode in episodes)
          if (hasSeasons
              ? (episode.season ?? 1) == wanted.season
              : isChosen)
            episode,
      ]),
      isWhole: false,
    );
  }

  Map<int, ModuleEpisode> _placed(
    (int?, int)? Function(EpisodeInfo info) placeOf,
  ) {
    final at = {
      for (final episode in episodes) (episode.season, episode.number): episode,
    };
    return {
      for (final info in wanted.details) info.number: ?at[placeOf(info)],
    };
  }

  /// By the numbers they have, which are those of the show.
  Map<int, ModuleEpisode> _counted(List<ModuleEpisode> episodes) {
    if (episodes.isEmpty) return const {};
    final numbers = episodes.map((episode) => episode.number);
    final (first, last) = (numbers.reduce(math.min), numbers.reduce(math.max));
    final count = wanted.count;
    // Later seasons often count on from the one before.
    final before = isLater && first > 1 && (count == null || last > count)
        ? first - 1
        : 0;
    // One or two more are extras. After that it is the next season.
    final end = count == null || last - before <= count + 2 ? last : count;
    return {
      for (final episode in episodes)
        if (episode.number - before <= end) episode.number - before: episode,
    };
  }
}
