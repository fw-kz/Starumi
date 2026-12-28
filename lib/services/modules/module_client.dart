import 'dart:convert';

import 'package:kazumi/services/modules/module_definition.dart';
import 'package:kazumi/services/modules/module_engine.dart';
import 'package:kazumi/services/modules/module_failure.dart';
import 'package:kazumi/services/modules/module_server.dart';
import 'package:kazumi/services/modules/module_web.dart';
import 'package:kazumi/utils/episode_number.dart';

/// A show or a film that a module has found.
class ModuleShow {
  const ModuleShow({
    required this.id,
    required this.title,
    this.firstYear,
  });

  /// Null for what was stored in a way that can't be read any more.
  static ModuleShow? fromJson(Object? json) => switch (json) {
        {'id': final String id, 'title': final String title} => ModuleShow(
            id: id,
            title: title,
            firstYear: json['year'] is int ? json['year'] as int : null,
          ),
        _ => null,
      };

  /// What the module calls it by, usually the address of its page.
  final String id;
  final String title;

  /// When it came out, if the module was asked for that.
  final int? firstYear;

  /// Many sites put it behind the title when there are two of the same name.
  int? get year =>
      firstYear ??
      int.tryParse(
          RegExp(r'\(((?:19|20)\d{2})\)').firstMatch(title)?.group(1) ?? '');

  /// Whether it was dubbed. Such a one is usually there beside the original.
  bool get isDub => _dub.hasMatch(title);

  /// The title without that.
  String get name => title.replaceFirst(_dub, '').trim();
  static final _dub = RegExp(
      r'\s*[\[(]\s*(?:english\s+)?dub(?:bed)?\s*[\])]|\s+dub(?:bed)?\s*$',
      caseSensitive: false);

  ModuleShow from(int? year) =>
      ModuleShow(id: id, title: title, firstYear: year);

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'year': ?firstYear,
      };
}

class ModuleEpisode {
  const ModuleEpisode({
    required this.id,
    required this.number,
    this.season,
    this.title = '',
  });

  /// Null for what was stored in a way that can't be read any more.
  static ModuleEpisode? fromJson(Object? json) => switch (json) {
        {'id': final String id, 'number': final int number} => ModuleEpisode(
            id: id,
            number: number,
            season: json['season'] is int ? json['season'] as int : null,
            title: '${json['title'] ?? ''}',
          ),
        _ => null,
      };

  /// What the module needs to find its video.
  final String id;

  /// As the site counts, which may start over with each season or not.
  final int number;

  /// Null when the site has no seasons.
  final int? season;
  final String title;

  Map<String, dynamic> toJson() => {
        'id': id,
        'number': number,
        'season': ?season,
        if (title.isNotEmpty) 'title': title,
      };
}

/// Subtitles that aren't in the video itself.
class ModuleSubtitles {
  const ModuleSubtitles({
    required this.address,
    this.label = '',
    this.language = '',
  });

  final Uri address;
  final String label;
  final String language;
}

/// Where an episode plays from.
class ModuleStream {
  const ModuleStream({
    required this.address,
    this.name = '',
    this.headers = const {},
    this.subtitles = const [],
  });

  final Uri address;

  /// Tells it from the others, such as "1080p" or a server. May be empty.
  final String name;

  /// What the site wants to see with each request for the video.
  final Map<String, String> headers;
  final List<ModuleSubtitles> subtitles;
}

/// Asks the script of [module], and puts what it says into the words of the
/// app. Scripts are written by many people, so it takes what it gets as well as
/// it can.
class ModuleClient {
  ModuleClient(this.module, this._engine, this._site);

  final ModuleDefinition module;
  final ModuleEngine _engine;
  final ModuleSite _site;

  /// Whether the script is still there to be asked.
  bool get isRunning => _engine.isRunning;

  void close() {
    _engine.close();
    _site.close();
  }

  /// Says what is wrong with a script that can't work.
  void check() {
    for (final function in const [
      'searchResults',
      'extractEpisodes',
      'extractStreamUrl',
    ]) {
      if (!_engine.functions.containsKey(function)) {
        throw ModuleFailure('The script of the module has no $function');
      }
    }
    if (!_fetchesItself && !module.searchPage.contains('%s')) {
      throw const ModuleFailure('The file of the module has no '
          '“searchBaseUrl” with %s for the title');
    }
  }

  /// Not every file says so, but the script then shows it.
  bool get _fetchesItself =>
      module.fetchesItself ?? _engine.functions['searchResults'] ?? false;

  Future<List<ModuleShow>> find(String title) async {
    final found = await _call(
      'searchResults',
      _fetchesItself
          ? title
          : await _page(module.searchPage
              .replaceAll('%s', Uri.encodeComponent(title))),
    );
    return _orBrowser([
      for (final item in _itemsOf(found))
        if ((_text(item['href']), readable(_text(item['title'])))
            case (final id, final title)
            when id.isNotEmpty && title.isNotEmpty)
          ModuleShow(id: id, title: title),
    ]);
  }

  /// The year in which [show] came out, or null when the module doesn't know.
  Future<int?> yearOf(ModuleShow show) async {
    if (!_engine.functions.containsKey('extractDetails')) return null;
    final found = await _call(
        'extractDetails', _fetchesItself ? show.id : await _page(show.id));
    final aired =
        _itemsOf(found).map((item) => _text(item['airdate'])).join(' ');
    return int.tryParse(
        RegExp(r'\b(?:19|20)\d{2}\b').firstMatch(aired)?.group(0) ?? '');
  }

  /// The episodes in the order of the site, without those that have no number,
  /// unless none has one.
  Future<List<ModuleEpisode>> episodesOf(ModuleShow show) async {
    final found = await _call(
        'extractEpisodes', _fetchesItself ? show.id : await _page(show.id));
    var items = [
      for (final item in _itemsOf(found))
        if (_text(item['href']).isNotEmpty) item,
    ];
    var numbers = [for (final item in items) _number(item['number'])];
    if (_isBackwards(numbers)) {
      items = items.reversed.toList();
      numbers = numbers.reversed.toList();
    }
    // The same number for all of them is as good as none.
    final isCounted =
        numbers.length > 1 && numbers.toSet().length == 1 ||
            numbers.every((number) => number == null || number == 0);
    final seasons = isCounted ? null : _seasonsOf(items, numbers);
    return _orBrowser([
      for (final (i, item) in items.indexed)
        if (isCounted ? i + 1 : numbers[i] case final number?)
          ModuleEpisode(
            id: _text(item['href']),
            number: number,
            season: seasons?[i],
            title: readable(_text(item['title'])),
          ),
    ]);
  }

  /// Some sites begin with the newest.
  static bool _isBackwards(List<int?> numbers) {
    final known = numbers.nonNulls.toList();
    for (var i = 1; i < known.length; i++) {
      if (known[i] >= known[i - 1]) return false;
    }
    return known.length > 1;
  }

  /// Most modules don't speak of seasons, but start over with the numbers.
  static List<int?>? _seasonsOf(
      List<Map<String, dynamic>> items, List<int?> numbers) {
    final named = [for (final item in items) _number(item['season'])];
    if (named.any((season) => season != null)) return named;
    var season = 1;
    int? before;
    final counted = <int?>[];
    for (final number in numbers) {
      if (number != null) {
        if (before != null && number < before) season++;
        before = number;
      }
      counted.add(season);
    }
    return season == 1 ? null : counted;
  }

  /// Where [episode] plays from, in the order of the module.
  Future<List<ModuleStream>> streamsOf(ModuleEpisode episode) async {
    final json = _json(await _ask('extractStreamUrl',
        _fetchesItself ? episode.id : await _page(episode.id)));
    var streams = json is! Map
        ? _streamsIn(json)
        : const ['streams', 'stream', 'streamUrl', 'url']
            .map((key) => _streamsIn(json[key]))
            .firstWhere((found) => found.isNotEmpty, orElse: () => const []);
    if (streams.isEmpty) streams = _streamsWithin(json);
    if (_orBrowser(streams).isEmpty) {
      throw ModuleFailure(
          switch (_reason) {
            null => 'The module has found no video for this episode',
            final reason => 'The module has found no video. $reason',
          },
          isMissing: true);
    }
    final shared = [
      if (json is Map)
        for (final key in const ['subtitles', 'subtitle', 'allSubtitles'])
          ..._subtitlesIn(json[key]),
    ];
    return [
      for (final stream in streams)
        ModuleStream(
          address: stream.address,
          name: stream.name,
          headers: stream.headers.isEmpty
              ? _usualHeaders
              : _withBrowser(stream.headers),
          subtitles: {
            for (final subtitles in [...stream.subtitles, ...shared])
              subtitles.address: subtitles,
          }.values.toList(),
        ),
    ];
  }

  /// Whether the video of [stream] is there. Fails when it isn't.
  Future<void> look(ModuleStream stream) async {
    final answer = await _site.ask(
      ModuleRequest(stream.address,
          headers: {...stream.headers, 'Range': 'bytes=0-0'}),
      reads: false,
    );
    if (answer.status >= 400) {
      throw ModuleFailure('${stream.address.host} doesn\'t hand out the video '
          '(${answer.status})');
    }
  }

  /// Without any of its own, a video is asked for as if from the page of the
  /// module's site.
  Map<String, String> get _usualHeaders => _withBrowser({
        if (module.site case final site?) ...{
          'Referer': '${site.origin}/',
          'Origin': site.origin,
        },
      });

  /// Many sites only hand a video out to the one that asked for its address.
  static Map<String, String> _withBrowser(Map<String, String> headers) =>
      headers.keys.any((name) => name.toLowerCase() == 'user-agent')
          ? headers
          : {...headers, 'User-Agent': ModuleSite.userAgent};

  static List<ModuleStream> _streamsIn(Object? json) => _named(
        json,
        addresses: const ['streamUrl', 'url', 'stream', 'file', 'src'],
        names: const ['title', 'name', 'label', 'quality', 'server'],
        make: (address, name, item) => ModuleStream(
          address: address,
          name: name,
          headers: _headersIn(item?['headers']),
          subtitles: _subtitlesIn(item?['subtitles'] ?? item?['subtitle']),
        ),
      );

  /// The videos in a [json] that is put together in a way of its own, such as
  /// by quality or by language.
  static List<ModuleStream> _streamsWithin(Object? json, [int depth = 0]) {
    if (depth == 4) return const [];
    if (json is List) {
      return [for (final item in json) ..._streamsWithin(item, depth + 1)];
    }
    if (json is! Map) return const [];
    final shared = _headersIn(json['headers']);
    final streams = <ModuleStream>[];
    for (final MapEntry(:key, :value) in json.entries) {
      if (_notVideo.hasMatch('$key')) continue;
      var found = _streamsIn(value);
      if (found.isEmpty) found = _streamsWithin(value, depth + 1);
      for (final stream in found) {
        if (_notVideoFile.hasMatch(stream.address.path)) continue;
        streams.add(ModuleStream(
          address: stream.address,
          name: stream.name.isEmpty ? '$key' : stream.name,
          headers: stream.headers.isEmpty ? shared : stream.headers,
          subtitles: stream.subtitles,
        ));
      }
    }
    return streams;
  }

  static final _notVideo = RegExp(
      r'subtitle|caption|track|header|referer|origin|image|poster|thumb|cover|page|'
      r'intro|outro|error',
      caseSensitive: false);

  /// "sub" can be the original with subtitles, or only those.
  static final _notVideoFile = RegExp(
      r'\.(vtt|srt|ass|jpe?g|png|webp|gif|html?|js|css)$',
      caseSensitive: false);

  static List<ModuleSubtitles> _subtitlesIn(Object? json) => _named(
        json,
        addresses: const ['url', 'file', 'src', 'address'],
        names: const ['label', 'title', 'name', 'lang', 'language'],
        make: (address, name, item) => ModuleSubtitles(
          address: address,
          label: name,
          language: _text(item?['lang'] ?? item?['language']),
        ),
      );

  /// Reads one address, an object with one, or a list of either. In a list of
  /// text, what isn't an address is the name of the one that follows.
  static List<T> _named<T>(
    Object? json, {
    required List<String> addresses,
    required List<String> names,
    required T Function(Uri address, String name, Map? item) make,
  }) {
    final found = <T>[];
    final seen = <Uri>{};
    var name = '';
    for (final item in json is List ? json : [json]) {
      switch (item) {
        case final Map map:
          final address = addresses
              .map((key) => _addressIn(map[key]))
              .nonNulls
              .firstOrNull;
          if (address == null || !seen.add(address)) continue;
          final called = names
              .map((key) => _text(map[key]))
              .firstWhere((text) => text.isNotEmpty, orElse: () => '');
          found.add(make(address, readable(called), map));
        case final String text:
          final address = _addressIn(text);
          if (address != null) {
            if (seen.add(address)) found.add(make(address, name, null));
            name = '';
          } else {
            name = readable(text.trim());
          }
      }
    }
    return found;
  }

  /// The player also opens files and other things, which are none of a module's
  /// business.
  static Uri? _addressIn(Object? json) {
    if (json is! String) return null;
    // Cut out of a page, it can still be written as it was there.
    var text = readable(json.trim().replaceAll(r'\/', '/'))
        .replaceAll(_lonePercent, '%25');
    if (text.length > 1 &&
        const {'"', '\''}.contains(text[0]) &&
        text.endsWith(text[0])) {
      text = text.substring(1, text.length - 1);
    }
    final address =
        Uri.tryParse(text.startsWith('//') ? 'https:$text' : text);
    return address != null &&
            address.host.isNotEmpty &&
            const {'http', 'https'}.contains(address.scheme)
        ? address
        : null;
  }

  static final _lonePercent = RegExp(r'%(?![0-9a-fA-F]{2})');

  static Map<String, String> _headersIn(Object? json) => {
        if (json is Map)
          for (final MapEntry(:key, :value) in json.entries)
            // What HTTP decides itself, and what could end a line early.
            if (value != null && !_notForPlayer.contains('$key'.toLowerCase()))
              '$key': '$value'.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ''),
      };

  static const _notForPlayer = {
    'host',
    'connection',
    'content-length',
    'accept-encoding',
    'range',
  };

  Future<Object?> _call(String function, String word) async =>
      _json(await _ask(function, word));

  Future<String> _ask(String function, String word) async {
    _engine
      ..lacks.clear()
      ..complaint = null;
    _site.trouble = null;
    try {
      return await _engine.call(function, [word]);
    } on ModuleFailure catch (failure) {
      if (failure.message.contains('_0xB4F2')) {
        throw _needsSora;
      }
      // What it stumbled over came after that.
      if (_missing case final failure?) throw failure;
      rethrow;
    }
  }

  /// Some scripts just find nothing when they can't open their site.
  List<T> _orBrowser<T>(List<T> found) => switch (_missing) {
        final failure? when found.isEmpty => throw failure,
        _ => found,
      };

  ModuleFailure? get _missing => _engine.lacks.isEmpty
      ? null
      : _engine.lacks.contains('_0xB4F2')
          ? _needsSora
          : _needsBrowser;

  /// Why a script has found nothing, if anybody knows. A site that didn't
  /// answer says more than what the script made of it.
  String? get _reason {
    if (_site.trouble case final trouble?) return trouble;
    final complaint = _engine.complaint?.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (complaint == null || complaint.isEmpty) return null;
    return 'It says: ${complaint.length > 160 ? '${complaint.substring(0, 160)}…' : complaint}';
  }

  static const _needsSora =
      ModuleFailure('This module only runs in the app Sora');

  static const _needsBrowser = ModuleFailure('This module opens its site in a '
      'hidden browser, which Starumi doesn\'t have');

  /// The page at [address], for a script that doesn't ask for it itself.
  Future<String> _page(String address) async {
    final whole = switch (module.site) {
      null => Uri.tryParse(address),
      final site => Uri.tryParse(address) == null
          ? null
          : site.resolve(address),
    };
    if (whole == null || whole.host.isEmpty) {
      throw ModuleFailure('“$address” isn\'t an address');
    }
    final answer = await _site.ask(ModuleRequest(whole));
    if (answer.status >= 400) {
      throw ModuleFailure('${whole.host} refused to answer '
          '(${answer.status})');
    }
    return answer.text();
  }

  /// What a script says is JSON, or else text.
  static Object? _json(String text) {
    try {
      final json = jsonDecode(text);
      // It can be text that was put into JSON once more.
      return json is String && json != text ? _json(json) : json;
    } on FormatException {
      return text;
    }
  }

  static List<Map<String, dynamic>> _itemsOf(Object? json) => [
        for (final item in switch (json) {
          final List list => list,
          final Map map => [map],
          _ => const [],
        })
          if (item is Map) Map<String, dynamic>.from(item),
      ];

  static String _text(Object? json) => switch (json) {
        final String text => text.trim(),
        final num number => '$number',
        _ => '',
      };

  /// A number, or what a name says. Half episodes don't count.
  static int? _number(Object? json) {
    final number = json is num ? json : num.tryParse(_text(json));
    if (number == null) {
      final text = _text(json);
      return text.isEmpty ? null : episodeNumberIn(text);
    }
    return number >= 0 && number == number.roundToDouble()
        ? number.toInt()
        : null;
  }

  static const _signs = {
    'amp': '&', 'quot': '"', 'apos': '\'', 'lt': '<', 'gt': '>', //
    'nbsp': ' ', 'ndash': '–', 'mdash': '—', 'hellip': '…', 'rsquo': '’',
    'lsquo': '‘', 'rdquo': '”', 'ldquo': '“', 'times': '×', 'eacute': 'é',
  };

  /// Text that was cut out of a page still has signs such as `&#39;` in it.
  static String readable(String text) => !text.contains('&')
      ? text
      : text.replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);'),
          (match) {
          final name = match[1]!;
          if (!name.startsWith('#')) return _signs[name] ?? match[0]!;
          final isHex = name[1] == 'x' || name[1] == 'X';
          final code = int.tryParse(name.substring(isHex ? 2 : 1),
              radix: isHex ? 16 : 10);
          return code == null || code < 32 || code > 0x10ffff
              ? match[0]!
              : String.fromCharCode(code);
        });
}
