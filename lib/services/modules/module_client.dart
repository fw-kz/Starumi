import 'package:kazumi/services/modules/module_definition.dart';
import 'package:kazumi/services/modules/module_server.dart';
import 'package:kazumi/utils/episode_number.dart';

/// A show or a film in the library of a module.
class ModuleShow {
  const ModuleShow(this.values, {this.isFilm = false});

  /// Null for what was stored in a way that can't be read any more.
  static ModuleShow? fromJson(Object? json) => switch (_stored(json)) {
        null => null,
        final values => ModuleShow(values, isFilm: (json! as Map)['film'] == true),
      };

  /// What the module takes from the answer, by the names it uses.
  final Map<String, String> values;

  /// A film is one video and has no list of episodes.
  final bool isFilm;

  String get id => values['id']!;

  /// Lists of files write a folder with a / at its end.
  String get title =>
      (values['title'] ?? '').replaceFirst(RegExp(r'/$'), '');
  String get originalTitle => values['originalTitle'] ?? '';

  /// When it first came out. Libraries write whole dates as well, and folders
  /// have it in their names.
  int? get year => int.tryParse(
      RegExp(r'(?:19|20)\d{2}').firstMatch(values['year'] ?? '')?.group(0) ??
          RegExp(r'\(((?:19|20)\d{2})\)').firstMatch(title)?.group(1) ??
          '');

  Map<String, dynamic> toJson() => {
        'values': values,
        if (isFilm) 'film': true,
      };
}

Map<String, String>? _stored(Object? json) {
  if (json is! Map || json['values'] is! Map) return null;
  final values = {
    for (final MapEntry(:key, :value) in (json['values'] as Map).entries)
      '$key': '$value',
  };
  return (values['id'] ?? '').isEmpty ? null : values;
}

class ModuleEpisode {
  const ModuleEpisode(this.values, {required this.number, this.season});

  /// Null for what was stored in a way that can't be read any more.
  static ModuleEpisode? fromJson(Object? json) => switch (_stored(json)) {
        final values? when (json! as Map)['number'] is int => ModuleEpisode(
            values,
            number: (json as Map)['number'] as int,
            season: json['season'] is int ? json['season'] as int : null,
          ),
        _ => null,
      };

  final Map<String, String> values;

  /// As the library counts, which may start over with each season or not.
  final int number;

  /// Null when the library has no seasons.
  final int? season;

  String get id => values['id']!;
  String get title => values['title'] ?? '';
  DateTime? get aired => DateTime.tryParse(values['aired'] ?? '');

  Map<String, dynamic> toJson() => {
        'values': values,
        'number': number,
        'season': ?season,
      };
}

/// The subtitles that a library keeps beside a video.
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
    this.headers = const {},
    this.subtitles = const [],
  });

  final Uri address;

  /// What the server wants to see with each request, such as a token.
  final Map<String, String> headers;
  final List<ModuleSubtitles> subtitles;
}

/// Asks the server of [module] in the way its file describes.
class ModuleClient {
  ModuleClient(
    this.module, {
    required ModuleServer server,
    required this.device,
    this.account = const {},
    bool isSigningIn = false,
  }) : server = server.of(account,
            timeout: module.timeout, isSigningIn: isSigningIn);

  final ModuleDefinition module;
  final ModuleServer server;

  /// Tells this phone from the others that are signed in to the server.
  final String device;

  /// What was entered to sign in, and what the server gave for it.
  final Map<String, String> account;

  /// Tries [entered] and returns the account to go on with. A password isn't
  /// part of it when the server gives something else in its place.
  Future<Map<String, String>> signIn(Map<String, String> entered) async {
    final values = <String, String>{};
    for (final field in module.fields) {
      var value = entered[field.key] ?? '';
      if (!field.isSecret) value = value.trim();
      if (value.isEmpty && field.isRequired) {
        throw ModuleFailure('Fill in “${field.label}”');
      }
      if (field.type == SignInFieldType.url && value.isNotEmpty) {
        final address = await server.addresses
            .read(value, until: field.until, trust: server.trust);
        if (address == null) {
          throw ModuleFailure('“$value” isn\'t the address of a server');
        }
        value = '$address';
        if (server.trust case final trust? when trust.goesFor(address)) {
          values.addAll(trust.entry);
        }
      }
      values[field.key] = value;
    }
    final request = module.signIn;
    if (request == null) return values;

    final Object? answer;
    try {
      answer = await _ask(request.request, values, headers: const {});
    } on ModuleFailure catch (failure) {
      if (!failure.needsSignIn) rethrow;
      throw const ModuleFailure('The server doesn\'t accept this. Check what '
          'you entered');
    }
    final kept = {
      for (final MapEntry(:key, :value) in request.keep.entries)
        key: value.textOf(answer),
    };
    if (kept.values.any((value) => value.isEmpty)) {
      throw const ModuleFailure('The server answered in a way this module '
          'doesn\'t know. The address may be wrong');
    }
    return {
      for (final MapEntry(:key, :value) in values.entries)
        if (!module.forSignInOnly.contains(key)) key: value,
      ...kept,
    };
  }

  Future<List<ModuleShow>> find(String title, {int? year}) async {
    final find = module.find;
    final answer = await _ask(find.request, {
      ...account,
      'title': title,
      'year': year == null ? '' : '$year',
    });
    return [
      for (final item in find.items.listOf(answer))
        if (find.where?.isMetBy(item) ?? true)
          if (_valuesOf(item, find.fields) case final values
              when values['id']!.isNotEmpty && values['title']!.isNotEmpty)
            ModuleShow(values, isFilm: module.film?.isMetBy(item) ?? false),
    ];
  }

  /// The episodes in the order of the library, without those that have no
  /// number, unless none has one.
  Future<List<ModuleEpisode>> episodesOf(ModuleShow show) async {
    final episodes = module.episodes;
    if (show.isFilm || episodes == null) {
      return [ModuleEpisode(show.values, number: 1)];
    }
    final answer = await _ask(
        episodes.request, {...account, ..._named('show', show.values)});
    final found = [
      for (final item in episodes.items.listOf(answer))
        if (episodes.where?.isMetBy(item) ?? true)
          if (_valuesOf(item, episodes.fields) case final values
              when values['id']!.isNotEmpty)
            values,
    ];
    final numbers = [for (final values in found) _number(values['number'])];
    final counted = numbers.every((number) => number == null);
    return [
      for (final (i, values) in found.indexed)
        if (counted ? i + 1 : numbers[i] case final number?)
          ModuleEpisode(values,
              number: number, season: _number(values['season'])),
    ];
  }

  Future<ModuleStream> play(ModuleShow show, ModuleEpisode episode) async {
    final play = module.play;
    final values = {
      ...account,
      ..._named('show', show.values),
      ..._named('episode', episode.values),
    };
    Object? answer;
    if (play.request case final request?) {
      answer = await _ask(request, values);
      values.addAll(_named('play', _valuesOf(answer, play.keep)));
    }
    final address = _addressOf(play.address, values);
    if (address == null) {
      throw const ModuleFailure('The server doesn\'t say where the video is',
          isMissing: true);
    }
    await server.check(address);
    if (!_mayGoTo(address, play.address, values)) {
      throw const ModuleFailure('The module wants to send your sign-in to '
          'another server');
    }
    // Nobody else gets to see what the module's own server is told.
    final isOwn = _isOwn(address, values);
    final ({Uri address, Map<String, String> headers}) video;
    try {
      video = await server.locate(address,
          headers: isOwn ? _headers(module.headers, values) : const {});
    } on ModuleFailure catch (failure) {
      if (failure.isMissing) {
        throw const ModuleFailure('There is no video where the module says '
            'that it is', isMissing: true);
      }
      if (isOwn || !failure.isRefusal) rethrow;
      // It says nothing about the account at the module's own server.
      throw ModuleFailure('The video is on another server, ${address.host}, '
          'which doesn\'t let Starumi have it');
    }
    return ModuleStream(
      address: video.address,
      headers: video.headers,
      subtitles: [
        if (play.subtitles case final subtitles?)
          for (final subtitle
              in _subtitles(subtitles, answer, values, episode.number))
            // The player asks for them in the same way as for the video.
            if (video.headers.isEmpty || _isOwn(subtitle.address, values))
              subtitle,
      ],
    );
  }

  Iterable<ModuleSubtitles> _subtitles(
    SubtitleList subtitles,
    Object? answer,
    Map<String, String> values,
    int episode,
  ) sync* {
    for (final item in subtitles.items.listOf(answer)) {
      if (!(subtitles.where?.isMetBy(item) ?? true)) continue;
      final found = _valuesOf(item, subtitles.fields);
      // A folder has those of all episodes.
      if (found['number'] case final number? when _number(number) != episode) {
        continue;
      }
      final address = _addressOf(
          subtitles.address, {...values, ..._named('subtitle', found)});
      if (address == null || !_mayGoTo(address, subtitles.address, values)) {
        continue;
      }
      yield ModuleSubtitles(
        address: address,
        label: found['label'] ?? '',
        language: found['language'] ?? '',
      );
    }
  }

  bool _isOwn(Uri address, Map<String, String> values) =>
      address.isScheme('http') || address.isScheme('https')
          ? address.origin == _base(values).origin
          : false;

  /// Whether nothing of the sign-in gets to another server with [address]. The
  /// address of a server isn't a secret.
  bool _mayGoTo(Uri address, String template, Map<String, String> values) =>
      _isOwn(address, values) ||
      const {'http', 'https'}.contains(address.scheme) &&
          !namesIn(template).any((name) =>
              account.containsKey(name) &&
              !module.fields.any((field) =>
                  field.key == name && field.type == SignInFieldType.url));

  static Map<String, String> _named(
          String whose, Map<String, String> values) =>
      {
        for (final MapEntry(:key, :value) in values.entries)
          '$whose.$key': value,
      };

  static Map<String, String> _valuesOf(
          Object? item, Map<String, ValuePath> fields) =>
      {
        for (final MapEntry(:key, :value) in fields.entries)
          key: value.textOf(item),
      };

  /// A number, or what the name of a file says. Half episodes don't count.
  static int? _number(String? text) {
    if (text == null || text.isEmpty) return null;
    final number = num.tryParse(text);
    if (number == null) return episodeNumberIn(text);
    return number >= 0 && number == number.roundToDouble()
        ? number.toInt()
        : null;
  }

  Future<Object?> _ask(
    ModuleRequest request,
    Map<String, String> values, {
    Map<String, String>? headers,
  }) {
    final all = {...values, 'device': device};
    final path = fillIn(request.path, all, encode: _encodeInPath);
    final query = {
      for (final MapEntry(:key, :value) in request.query.entries)
        if (!_isBlank(value, all))
          if (fillIn(value, all) case final value when value.isNotEmpty)
            key: value,
    };
    final address = Uri.parse('${_base(all)}$path');
    return server.ask(
      query.isEmpty
          ? address
          : address.replace(
              queryParameters: {...address.queryParameters, ...query}),
      method: request.method,
      headers: {
        ..._headers(headers ?? module.headers, all),
        ..._headers(request.headers, all),
      },
      body: request.body == null ? null : fillInBody(request.body, all),
      form: switch (request.form) {
        null => null,
        final form => {
            for (final MapEntry(:key, :value) in form.entries)
              key: fillIn(value, all),
          },
      },
    );
  }

  /// What every address of the module starts with, without a / at its end.
  Uri _base(Map<String, String> values) {
    final base = Uri.tryParse(
        fillIn(module.baseUrl, values).replaceFirst(RegExp(r'/+$'), ''));
    if (base == null ||
        base.host.isEmpty ||
        !const {'http', 'https'}.contains(base.scheme)) {
      throw const ModuleFailure('Enter the address of the server',
          needsSignIn: true);
    }
    return base;
  }

  /// What HTTP itself decides, and nobody else.
  static const _reserved = {
    'host',
    'connection',
    'content-length',
    'transfer-encoding',
  };

  static Map<String, String> _headers(
          Map<String, String> headers, Map<String, String> values) =>
      {
        for (final MapEntry(:key, :value) in headers.entries)
          if (!_reserved.contains(key.toLowerCase()) && !_isBlank(value, values))
            if (fillIn(value, values).replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '')
                case final value when value.isNotEmpty)
              key: value,
      };

  /// Whether [text] has names in it, but nothing to put in their place.
  static bool _isBlank(String text, Map<String, String> values) =>
      namesIn(text).isNotEmpty &&
      namesIn(text).every((name) => (values[name] ?? '').isEmpty);

  /// Null when something that belongs into the address isn't known.
  Uri? _addressOf(String template, Map<String, String> values) {
    final all = {...values, 'device': device};
    if (namesIn(template).any((name) => (all[name] ?? '').isEmpty)) return null;
    // A whole address, or the beginning of one, is already the way it has to
    // be.
    final first = RegExp(r'^\{([^}]*)\}').firstMatch(template);
    final start = first == null ? '' : all[first.group(1)!]!;
    final rest = template.substring(first?.end ?? 0);
    final mark = rest.indexOf('?');
    final path = mark < 0 ? rest : rest.substring(0, mark);
    final query = mark < 0 ? '' : rest.substring(mark);
    final whole = start +
        fillIn(path, all, encode: _encodeInPath) +
        fillIn(query, all, encode: (_, value) => Uri.encodeComponent(value));
    final address = Uri.tryParse(whole);
    if (address == null) return null;
    if (address.hasScheme) return address;
    if (whole.startsWith('//')) return Uri.tryParse('https:$whole');
    return Uri.tryParse(
        '${_base(all)}${whole.startsWith('/') ? '' : '/'}$whole');
  }

  /// What comes from the server may be a path of several parts. A title with a
  /// / in it isn't.
  static String _encodeInPath(String name, String value) => name.contains('.')
      ? value.split('/').map(Uri.encodeComponent).join('/')
      : Uri.encodeComponent(value);
}
