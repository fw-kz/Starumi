/// Finds a show of AniList in the library of a module.
///
/// AniList has an entry for each season, and often one for each half of it.
/// Most libraries have one show with seasons in it.
library;

import 'dart:math' as math;

import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/services/modules/module_models.dart';
import 'package:kazumi/services/show_details_service.dart';

/// [episodes] without those that have no number, unless none has one. They get
/// theirs from their order then.
List<RemoteEpisodeItem> numbered(List<RemoteEpisodeItem> episodes) {
  if (episodes.any((episode) => episode.episodeNumber != null)) {
    return [
      for (final episode in episodes)
        if (episode.episodeNumber != null) episode,
    ];
  }
  return [
    for (final (i, episode) in episodes.indexed)
      RemoteEpisodeItem(
        episodeId: episode.episodeId,
        title: episode.title,
        season: episode.season,
        episodeNumber: i + 1,
        aired: episode.aired,
      ),
  ];
}

extension on RemoteEpisodeItem {
  /// See [numbered].
  int get number => episodeNumber!;
}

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

/// How well something in a library fits a show.
enum Fit {
  /// It has the name of the show, or of the first season of it.
  same,

  /// One of the names is the beginning of the other.
  part,

  /// The library found it, but goes by another name.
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

  /// The year a library has for it, which is that of the first season. Null
  /// when nobody can say.
  int? get seriesYear => isLater ? null : year;

  /// Null when AniList doesn't say what it is.
  bool? get isFilm => switch (show.images['format'] ?? '') {
        '' => null,
        final format => format == 'MOVIE',
      };

  /// Whether a library could have it as a film, without a list of episodes.
  bool get mayBeFilm => isFilm != false || count == 1;

  /// Libraries often keep those with the show they belong to, as season 0.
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

  /// Whether its name leaves open where in the library it begins.
  bool get isPart => _mainNames.any((name) => name.isPart);

  /// What to look for, the most promising first. A library rarely finds more
  /// than what has all the words.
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
      if (key.length >= 2) found.putIfAbsent(key, () => text.trim());
    }

    for (final title in titles) {
      add(_withoutSeason(title));
    }
    final start = titles.first.split(RegExp(r':\s|\s[-–—~]')).first;
    if (start.trim().length >= 4) add(_withoutSeason(start));
    return found.values.take(4).toList();
  }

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

  Fit fitOf(RemoteShowMatch found) {
    var best = Fit.other;
    for (final name in _namesOf(found)) {
      for (final wanted in _names) {
        final fit = _compare(wanted, name);
        if (fit.index < best.index) best = fit;
      }
    }
    return best;
  }

  static List<ShowName> _namesOf(RemoteShowMatch found) => [
        for (final title in {
          found.title,
          found.originalTitle,
          found.title.replaceAll(_tags, ' '),
        })
          if (title.trim().isNotEmpty) ShowName(title),
      ];

  /// Who made a folder, and what its name says about the videos in it.
  static final _tags = RegExp(
    r'^\s*\[[^\]]*\]|'
    r'[\[(][^\])]*\b(?:\d{3,4}p|bd|bdrip|blu-?ray|web|web-?rip|web-?dl|dvd|'
    r'dvdrip|[hx]\.?26[45]|hevc|av1|10-?bit|batch|dual[ -]audio|'
    r'\d+\s*[-~]\s*\d+)\b[^\])]*[\])]',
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
  bool _isSeasonItself(RemoteShowMatch found) =>
      isLater &&
      _namesOf(found).any((name) =>
          name.isLater &&
          _names.any((wanted) =>
              wanted.whole == name.whole || _isSameSeason(wanted, name)));

  /// Whether the years speak against it. A series has the year of its first
  /// season.
  bool _isAnotherYear(RemoteShowMatch found) {
    final (wanted, other) = (year, found.year ?? _yearIn(found.title));
    if (wanted == null || other == null) return false;
    return isLater && !_isSeasonItself(found)
        ? other > wanted
        : (other - wanted).abs() > 1;
  }

  /// The names of folders often end with it.
  static int? _yearIn(String title) => int.tryParse(
      RegExp(r'\(((?:19|20)\d{2})\)').firstMatch(title)?.group(1) ?? '');

  /// Which of [episodes], those of [found], belong to this show. They have to
  /// have numbers. With [isChosen] somebody has said that it is the one, and
  /// with [season] which season of it.
  ModuleListing listing(
    RemoteShowMatch found,
    List<RemoteEpisodeItem> episodes, {
    bool isChosen = false,
    int? season,
  }) {
    final fit = fitOf(found);
    // A film has no episodes and is played itself.
    if (episodes.singleOrNull?.episodeId == found.showId) {
      return ModuleListing(
        show: found,
        episodes: {1: episodes.single},
        isClear: true,
        isSure: fit == Fit.same && isFilm != false && !_isAnotherYear(found),
      );
    }
    // A folder has no seasons, whichever one it is.
    final itself = _isSeasonItself(found) ||
        isChosen && episodes.every((episode) => episode.season == null);
    final wantedSeason = season ?? (itself ? 1 : this.season);
    final (:byNumber, :isProven) = _EpisodeMatcher(
      this,
      [
        for (final episode in episodes)
          if (season == null ? episode.season != 0 : episode.season == season)
            episode,
      ],
      season: wantedSeason,
    ).match();
    return ModuleListing(
      show: found,
      season: season,
      episodes: byNumber,
      isClear: isProven ||
          {
                for (final episode in episodes)
                  if (episode.season != 0 || _mayBeSpecial) episode.season,
              }.length <
              2,
      isSure: byNumber.isNotEmpty &&
          isFilm != true &&
          switch (fit) {
            Fit.same => isProven ||
                !_isAnotherYear(found) && (itself || !isPart),
            Fit.part => isProven,
            Fit.other => false,
          },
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
    final show = RemoteShowMatch.fromJson(json['show']);
    final episodes = json['episodes'];
    if (show == null || episodes is! List) return null;
    return ModuleListing(
      show: show,
      season: json['season'] is int ? json['season'] as int : null,
      isSure: json['sure'] == true,
      episodes: {
        for (final entry in episodes.whereType<Map>())
          if ((entry['at'], RemoteEpisodeItem.fromJson(entry))
              case (final int number, final episode?))
            number: episode,
      },
    );
  }

  final RemoteShowMatch show;

  /// Only when somebody has chosen it.
  final int? season;
  final Map<int, RemoteEpisodeItem> episodes;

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

/// Finds the episodes of a show among those of a library, whichever way the
/// library counts them.
class _EpisodeMatcher {
  _EpisodeMatcher(this.wanted, this.episodes, {required this.season});

  final WantedShow wanted;

  /// Without the specials.
  final List<RemoteEpisodeItem> episodes;
  final int? season;

  static const _tolerance = Duration(days: 3);

  ({Map<int, RemoteEpisodeItem> byNumber, bool isProven}) match() {
    // Where TheTVDB puts each of them comes first, since it also knows shows
    // that start in the middle of a season.
    final seasons = {for (final episode in episodes) episode.season};
    final byPlace = _byPlace((info) => switch (info.place) {
          (:final season, :final number) => (season, number),
          null => null,
        });
    if (byPlace != null) return byPlace;
    if (seasons.length == 1) {
      final byOverall = _byPlace((info) => switch (info.overall) {
            final number? => (seasons.single, number),
            null => null,
          });
      if (byOverall != null) return byOverall;
    }
    if (_fromFirstDay() case final found? when found.isNotEmpty) {
      return (byNumber: found, isProven: true);
    }
    return (byNumber: _bySeason(seasons), isProven: false);
  }

  /// Null when it doesn't lead to episodes, or to such that came out on other
  /// days.
  ({Map<int, RemoteEpisodeItem> byNumber, bool isProven})? _byPlace(
    (int?, int)? Function(EpisodeInfo info) placeOf,
  ) {
    final at = {
      for (final episode in episodes) (episode.season, episode.number): episode,
    };
    final found = <int, RemoteEpisodeItem>{};
    var right = 0, wrong = 0;
    for (final info in wanted.details) {
      final episode = at[placeOf(info)];
      if (episode == null) continue;
      if ((info.airDate, episode.aired) case (final day?, final other?)) {
        if (day.difference(other).abs() > _tolerance) {
          wrong++;
          continue;
        }
        right++;
      }
      found[info.number] = episode;
    }
    if (found.isEmpty || wrong > right) return null;
    // Without days, a season that TheTVDB counts and the title doesn't speak of
    // could as well be another one here.
    return (byNumber: found, isProven: right > 0);
  }

  /// Counts from the episode that came out when the show began.
  Map<int, RemoteEpisodeItem>? _fromFirstDay() {
    final start = wanted.start;
    if (start == null) return null;
    RemoteEpisodeItem? first;
    var closest = _tolerance;
    for (final episode in episodes) {
      final aired = episode.aired;
      if (aired == null) continue;
      final away = aired.difference(start).abs();
      if (away < closest) {
        first = episode;
        closest = away;
      }
    }
    if (first == null) return null;
    final last = wanted.count;
    final found = <int, RemoteEpisodeItem>{};
    var before = first.number - 1;
    var season = first.season;
    var counted = 0;
    final inOrder = [...episodes]..sort(_inOrder);
    for (final episode in inOrder) {
      if (_inOrder(episode, first) < 0) continue;
      if (episode.season != season) {
        // A show that goes on for longer than the season is counted on.
        if (last == null || counted >= last) break;
        season = episode.season;
        // Most libraries start over with 1.
        if (episode.number <= counted + before) before = -counted;
      }
      final number = episode.number - before;
      if (last != null && number > last) break;
      found[number] = episode;
      counted = math.max(counted, number);
    }
    return found;
  }

  static int _inOrder(RemoteEpisodeItem a, RemoteEpisodeItem b) {
    final bySeason = (a.season ?? 1).compareTo(b.season ?? 1);
    return bySeason != 0 ? bySeason : a.number.compareTo(b.number);
  }

  Map<int, RemoteEpisodeItem> _bySeason(Set<int?> seasons) {
    final season = this.season;
    if (season == null || episodes.isEmpty) return const {};
    final chosen = [
      for (final episode in episodes)
        // The only season a library has may be called by its year.
        if ((episode.season ?? 1) == season ||
            seasons.length == 1 && season == 1)
          episode,
    ];
    if (chosen.isEmpty) return const {};
    // Later seasons often count on from the one before.
    final numbers = chosen.map((episode) => episode.number);
    final count = wanted.count;
    final before = (season > 1 || wanted.isLater) &&
            numbers.reduce(math.min) > 1 &&
            (count == null || numbers.reduce(math.max) > count)
        ? numbers.reduce(math.min) - 1
        : 0;
    return {
      for (final episode in chosen) episode.number - before: episode,
    };
  }
}
