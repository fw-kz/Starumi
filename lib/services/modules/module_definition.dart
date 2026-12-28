/// What the file of a module says. A module describes the requests that
/// somebody's video library answers, such as a Jellyfin server. It holds no
/// code, so nothing in it can run. `docs/MODULES.md` explains each part.
library;

/// Something in a module's file is missing or wrong.
class ModuleFormatException implements Exception {
  const ModuleFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ModuleDefinition {
  ModuleDefinition._({
    required this.json,
    required this.id,
    required this.name,
    required this.version,
    required this.author,
    required this.description,
    required this.server,
    required this.icon,
    required this.baseUrl,
    required this.timeout,
    required this.testTitle,
    required this.fields,
    required this.signIn,
    required this.headers,
    required this.find,
    required this.film,
    required this.episodes,
    required this.play,
  });

  static const format = 'starumi.module';
  static const formatVersion = 1;

  factory ModuleDefinition.read(Object? json) {
    if (json is! Map || json['format'] != format) {
      throw const ModuleFormatException('This isn\'t a module for Starumi');
    }
    _checkVersion(json['formatVersion']);
    final file = _Reader(Map<String, dynamic>.from(json), 'The module');
    final id = file.text('id');
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$').hasMatch(id)) {
      throw const ModuleFormatException(
          'The "id" may have letters, digits, dots and dashes only');
    }
    final account = file.object('signIn');
    final fields = [
      for (final field in account?.objects('fields') ?? const <_Reader>[])
        SignInField._read(field),
    ];
    final requests = file.needObject('requests');
    final find = requests.needObject('find');
    final episodes = requests.object('episodes');
    final play = requests.needObject('play');
    final signIn = account?.object('request');
    final module = ModuleDefinition._(
      json: file.map,
      id: id,
      name: file.text('name'),
      version: file.text('version'),
      author: file.text('author'),
      description: file.text('description', orElse: ''),
      server: file.text('server'),
      icon: file.text('icon', orElse: ''),
      baseUrl: file.text('baseUrl'),
      timeout: switch (file.map['timeout']) {
        null => null,
        final num seconds =>
          Duration(seconds: seconds.clamp(2, 60).round()),
        _ => throw const ModuleFormatException(
            '"timeout" has to be a number of seconds, from 2 to 60'),
      },
      testTitle: file.text('testTitle', orElse: ''),
      fields: fields,
      signIn: signIn == null ? null : SignInRequest._read(signIn),
      headers: file.texts('headers'),
      find: ListRequest._read(find, const ['id', 'title']),
      film: Conditions._read(find.map['film'], find.place),
      episodes: episodes == null
          ? null
          : ListRequest._read(episodes, const ['id']),
      play: PlayRequest._read(play),
    );
    if (module.episodes == null && module.film == null) {
      throw const ModuleFormatException(
          'The module needs "requests.episodes", unless it says with "film" '
          'that it only has films');
    }
    module._checkNames();
    return module;
  }

  /// The file as it was read, which is what the app keeps.
  final Map<String, dynamic> json;

  final String id;
  final String name;
  final String version;
  final String author;
  final String description;

  /// Whose videos these are, in words, such as "Your own Jellyfin server".
  final String server;

  /// The server itself, if everybody who has the module uses the same one. It
  /// can't be called something else then.
  String? get host =>
      namesIn(baseUrl).isEmpty ? Uri.tryParse(baseUrl)?.host : null;

  /// The address of a small picture.
  final String icon;

  /// What each request starts with, usually an address that was entered.
  final String baseUrl;

  /// How long the server has for each answer, if it needs a time of its own.
  final Duration? timeout;

  /// Something to look for in a test, when no show is at hand.
  final String testTitle;

  /// What to ask for before the first request.
  final List<SignInField> fields;

  /// Turns what was entered into something to go on with, such as a token.
  final SignInRequest? signIn;

  /// Sent with everything that goes to the module's own server.
  final Map<String, String> headers;

  final ListRequest find;

  /// Which of the shows are a single video.
  final Conditions? film;
  final ListRequest? episodes;
  final PlayRequest play;

  bool get needsSignIn => fields.isNotEmpty;

  /// What of the sign-in is only good for the request that uses it, and isn't
  /// kept after that.
  Set<String> get forSignInOnly => {
        if (signIn != null)
          for (final field in fields)
            if (field.type == SignInFieldType.password) field.key,
      };

  /// A name in braces that stands for nothing would only show once somebody
  /// wants to watch something.
  void _checkNames() {
    final entered = {for (final field in fields) field.key};
    for (final name in entered) {
      if (_given.contains(name)) {
        throw ModuleFormatException(
            'A sign-in field can\'t be called "$name", because the app uses '
            'that name itself');
      }
    }
    void check(String place, Iterable<String> texts, Set<String> known) {
      for (final text in texts) {
        for (final name in namesIn(text)) {
          if (known.contains(name)) continue;
          throw ModuleFormatException(forSignInOnly.contains(name)
              ? '{$name} can only be used in "signIn.request"'
              : '{$name} in "$place" stands for nothing');
        }
      }
    }

    check('baseUrl', [baseUrl], entered);
    if (signIn case final request?) {
      check('signIn.request', request.request._texts, {...entered, 'device'});
    }
    final account = {
      ...entered.difference(forSignInOnly),
      ...?signIn?.keep.keys,
      'device',
    };
    check('headers', headers.values, account);
    check('requests.find', find.request._texts, {...account, 'title', 'year'});
    final show = {
      ...account,
      for (final name in find.fields.keys) 'show.$name',
    };
    if (episodes case final request?) {
      check('requests.episodes', request.request._texts, show);
    }
    final episode = {
      ...show,
      // A film is its own episode.
      if (film != null)
        for (final name in find.fields.keys) 'episode.$name',
      for (final name in episodes?.fields.keys ?? const <String>[])
        'episode.$name',
    };
    if (play.request case final request?) {
      check('requests.play', request._texts, episode);
    }
    final answer = {
      ...episode,
      for (final name in play.keep.keys) 'play.$name',
    };
    check('requests.play.address', [play.address], answer);
    if (play.subtitles case final subtitles?) {
      check('requests.play.subtitles', [
        subtitles.address
      ], {
        ...answer,
        for (final name in subtitles.fields.keys) 'subtitle.$name',
      });
    }
  }

  static const _given = {'title', 'year', 'device'};
}

void _checkVersion(Object? version) {
  if (version is! int) {
    throw const ModuleFormatException('The file needs a "formatVersion"');
  }
  if (version > ModuleDefinition.formatVersion) {
    throw const ModuleFormatException(
        'This module was made for a newer version of Starumi');
  }
}

enum SignInFieldType { url, text, password, token }

/// Something to enter before the module can be used.
class SignInField {
  const SignInField({
    required this.key,
    required this.label,
    this.type = SignInFieldType.text,
    this.isRequired = true,
    this.initial = '',
    this.help = '',
    this.until = '',
  });

  factory SignInField._read(_Reader field) {
    final key = field.text('key');
    if (!_canBeCalled(key)) {
      throw ModuleFormatException('The "key" of a sign-in field may have '
          'letters, digits and _ only, unlike "$key"');
    }
    final type = field.text('type', orElse: 'text');
    return SignInField(
      key: key,
      label: field.text('label'),
      type: SignInFieldType.values.asNameMap()[type] ??
          (throw ModuleFormatException('The field "$key" has the type "$type". '
              'There are url, text, password and token')),
      isRequired: field.map['required'] != false,
      initial: field.text('default', orElse: ''),
      help: field.text('help', orElse: ''),
      until: field.text('until', orElse: ''),
    );
  }

  final String key;
  final String label;
  final SignInFieldType type;
  final bool isRequired;
  final String initial;
  final String help;

  /// An address is only needed up to here. It is often copied from a browser,
  /// together with the page that was open.
  final String until;

  /// Whether to show dots in the place of what is entered.
  bool get isSecret =>
      type == SignInFieldType.password || type == SignInFieldType.token;
}

/// One request to the module's own server.
class ModuleRequest {
  ModuleRequest._({
    required this.method,
    required this.path,
    required this.query,
    required this.headers,
    required this.body,
    required this.form,
  });

  factory ModuleRequest._read(_Reader request, {String method = 'GET'}) {
    final path = request.text('path');
    if (!path.startsWith('/')) {
      throw ModuleFormatException('The "path" in "${request.place}" has to '
          'start with /. Every request goes to the "baseUrl"');
    }
    final chosen = request.text('method', orElse: method).toUpperCase();
    if (!const {'GET', 'POST'}.contains(chosen)) {
      throw ModuleFormatException('"${request.place}" uses $chosen. There are '
          'GET and POST');
    }
    return ModuleRequest._(
      method: chosen,
      path: path,
      query: request.texts('query'),
      headers: request.texts('headers'),
      body: request.map['body'],
      form: request.map['form'] == null ? null : request.texts('form'),
    );
  }

  final String method;
  final String path;
  final Map<String, String> query;
  final Map<String, String> headers;

  /// Sent as JSON.
  final Object? body;

  /// Sent the way a form on a web page is.
  final Map<String, String>? form;

  Iterable<String> get _texts sync* {
    yield path;
    yield* query.values;
    yield* headers.values;
    yield* form?.values ?? const [];
    yield* _textsIn(body);
  }

  static Iterable<String> _textsIn(Object? body) sync* {
    switch (body) {
      case final String text:
        yield text;
      case final Map map:
        for (final value in map.values) {
          yield* _textsIn(value);
        }
      case final List list:
        for (final value in list) {
          yield* _textsIn(value);
        }
    }
  }
}

class SignInRequest {
  SignInRequest._(this.request, this.keep);

  factory SignInRequest._read(_Reader request) {
    final keep = request.paths('keep');
    if (keep.isEmpty) {
      throw const ModuleFormatException(
          '"signIn.request" has to say with "keep" what to go on with');
    }
    for (final name in keep.keys) {
      // The app keeps what people have decided about the server beside these.
      if (!_canBeCalled(name)) {
        throw ModuleFormatException('The names in "signIn.request.keep" may '
            'have letters, digits and _ only, unlike "$name"');
      }
    }
    return SignInRequest._(ModuleRequest._read(request, method: 'POST'), keep);
  }

  final ModuleRequest request;

  /// What to keep of the answer.
  final Map<String, ValuePath> keep;
}

/// A request whose answer has a list in it.
class ListRequest {
  ListRequest._(this.request, this.items, this.where, this.fields);

  factory ListRequest._read(_Reader request, List<String> needed) {
    final fields = request.paths('fields');
    for (final name in needed) {
      if (!fields.containsKey(name)) {
        throw ModuleFormatException(
            'The "fields" in "${request.place}" need "$name"');
      }
    }
    return ListRequest._(
      ModuleRequest._read(request),
      ValuePath._read(request.map['items'] ?? '', '${request.place}.items'),
      Conditions._read(request.map['where'], request.place),
      fields,
    );
  }

  final ModuleRequest request;

  /// Where the list is in the answer.
  final ValuePath items;
  final Conditions? where;

  /// What to take from each item, by the name the module uses for it.
  final Map<String, ValuePath> fields;
}

/// How to get at the video of an episode.
class PlayRequest {
  PlayRequest._(this.request, this.keep, this.address, this.subtitles);

  factory PlayRequest._read(_Reader play) => PlayRequest._(
        play.map['path'] == null ? null : ModuleRequest._read(play),
        play.paths('keep'),
        play.text('address'),
        switch (play.object('subtitles')) {
          null => null,
          final subtitles => SubtitleList._read(subtitles),
        },
      );

  /// Null when the address is known without asking.
  final ModuleRequest? request;
  final Map<String, ValuePath> keep;
  final String address;
  final SubtitleList? subtitles;
}

/// The subtitles that don't come with the video itself.
class SubtitleList {
  SubtitleList._(this.items, this.where, this.fields, this.address);

  factory SubtitleList._read(_Reader subtitles) => SubtitleList._(
        ValuePath._read(subtitles.map['items'] ?? '', '${subtitles.place}.items'),
        Conditions._read(subtitles.map['where'], subtitles.place),
        subtitles.paths('fields'),
        subtitles.text('address'),
      );

  final ValuePath items;
  final Conditions? where;
  final Map<String, ValuePath> fields;
  final String address;
}

/// Where something is in an answer, such as `User.Id` or `Files[0].name`. Of
/// several places the first that has something counts.
class ValuePath {
  const ValuePath._(this._ways);

  factory ValuePath._read(Object? json, String place) {
    final ways = json is List ? json : [json];
    if (ways.isEmpty || ways.any((way) => way is! String)) {
      throw ModuleFormatException('"$place" has to be a path such as "User.Id"');
    }
    return ValuePath._([
      for (final way in ways)
        [
          for (final step in RegExp(r'[^.\[\]]+').allMatches('$way'))
            step.group(0)!,
        ],
    ]);
  }

  final List<List<String>> _ways;

  Object? of(Object? json) {
    for (final way in _ways) {
      Object? value = json;
      for (final step in way) {
        value = switch (value) {
          final Map map => map[step],
          final List list => switch (int.tryParse(step)) {
              final index? when index >= 0 && index < list.length =>
                list[index],
              _ => null,
            },
          _ => null,
        };
        if (value == null) break;
      }
      if (value != null && value != '') return value;
    }
    return null;
  }

  /// The same as text, empty when there is nothing. A list or an object isn't
  /// something to show or to send.
  String textOf(Object? json) => switch (of(json)) {
        final String text => text.trim(),
        final num number => '$number',
        final bool yes => '$yes',
        _ => '',
      };

  /// What is a list there. A single object counts as a list of one.
  List<Object?> listOf(Object? json) => switch (of(json)) {
        final List list => list,
        final Map map => [map],
        _ => const [],
      };
}

/// What an item has to say to count, such as `"Type": "Movie"`. A star stands
/// for any beginning or end, as in `"name": "*.mkv"`.
class Conditions {
  const Conditions._(this._allowed);

  static Conditions? _read(Object? json, String place) {
    if (json == null) return null;
    if (json is! Map || json.isEmpty) {
      throw ModuleFormatException('A condition in "$place" has to be an object '
          'such as {"Type": "Movie"}');
    }
    return Conditions._([
      for (final MapEntry(:key, :value) in json.entries)
        (ValuePath._read('$key', place), value is List ? value : [value]),
    ]);
  }

  final List<(ValuePath, List)> _allowed;

  bool isMetBy(Object? item) => _allowed.every((condition) {
        final (path, allowed) = condition;
        final found = '${path.of(item) ?? ''}'.toLowerCase();
        return allowed
            .any((value) => _fits('${value ?? ''}'.toLowerCase(), found));
      });

  static bool _fits(String wanted, String found) {
    if (wanted.length > 1 && wanted.startsWith('*')) {
      return found.endsWith(wanted.substring(1));
    }
    if (wanted.length > 1 && wanted.endsWith('*')) {
      return found.startsWith(wanted.substring(0, wanted.length - 1));
    }
    return wanted == found;
  }
}

final _name = RegExp(r'\{([A-Za-z][A-Za-z0-9_.]*)\}');

/// Whether something in the account can have this name.
bool _canBeCalled(String name) =>
    RegExp(r'^[A-Za-z][A-Za-z0-9_]*$').hasMatch(name);

/// The names in braces that [text] has.
Iterable<String> namesIn(String text) =>
    _name.allMatches(text).map((match) => match.group(1)!);

/// Puts [values] in the place of the names in braces.
String fillIn(
  String text,
  Map<String, String> values, {
  String Function(String name, String value)? encode,
}) =>
    text.replaceAllMapped(_name, (match) {
      final name = match.group(1)!;
      final value = values[name] ?? '';
      return encode == null ? value : encode(name, value);
    });

/// The same in everything a JSON [body] has.
Object? fillInBody(Object? body, Map<String, String> values) => switch (body) {
      final String text => fillIn(text, values),
      final Map map => {
          for (final MapEntry(:key, :value) in map.entries)
            '$key': fillInBody(value, values),
        },
      final List list => [for (final value in list) fillInBody(value, values)],
      _ => body,
    };

/// A list of modules that somebody keeps, each with the address of its file.
class ModuleRepository {
  const ModuleRepository({
    required this.address,
    required this.name,
    required this.author,
    required this.modules,
  });

  static const format = 'starumi.repository';

  /// A list of the second format doesn't say what it is.
  static bool isOne(Object? json) => switch (json) {
        {'format': format} => true,
        {'modules': List _} => !json.containsKey('format'),
        _ => false,
      };

  /// Entries that can't be read are left out, so that one mistake doesn't take
  /// the others away.
  factory ModuleRepository.read(Object? json, {required Uri address}) {
    if (!isOne(json)) {
      throw const ModuleFormatException(
          'This isn\'t a list of modules for Starumi');
    }
    final file =
        _Reader(Map<String, dynamic>.from(json! as Map), 'The list');
    if (file.map['format'] != null) _checkVersion(file.map['formatVersion']);
    return ModuleRepository(
      address: address,
      name: file.text('name', orElse: address.host),
      author: file.text('author', orElse: ''),
      modules: [
        for (final entry in file.objects('modules'))
          ?RepositoryEntry._read(entry, address),
      ],
    );
  }

  final Uri address;
  final String name;
  final String author;
  final List<RepositoryEntry> modules;
}

class RepositoryEntry {
  const RepositoryEntry({
    required this.address,
    required this.id,
    required this.name,
    required this.version,
    required this.description,
  });

  static RepositoryEntry? _read(_Reader entry, Uri list) {
    try {
      return RepositoryEntry(
        // Usually a file beside the list.
        address: list.resolve(entry.text('url')),
        id: entry.text('id'),
        name: entry.text('name'),
        version: entry.text('version', orElse: ''),
        description: entry.text('description', orElse: ''),
      );
    } on FormatException {
      return null;
    } on ModuleFormatException {
      return null;
    }
  }

  /// Where the file of the module is.
  final Uri address;
  final String id;
  final String name;
  final String version;
  final String description;
}

/// Whether [version] comes after [than], such as 1.10 after 1.9.
bool isNewerVersion(String version, String than) {
  List<int> parts(String text) => [
        for (final part in RegExp(r'\d+').allMatches(text))
          int.tryParse(part.group(0)!) ?? 0,
      ];
  final a = parts(version), b = parts(than);
  for (var i = 0; i < a.length || i < b.length; i++) {
    final difference =
        (i < a.length ? a[i] : 0) - (i < b.length ? b[i] : 0);
    if (difference != 0) return difference > 0;
  }
  return false;
}

/// Reads one object of a file and says where something is wrong.
class _Reader {
  _Reader(this.map, this.place);

  final Map<String, dynamic> map;
  final String place;

  String _placeOf(String key) =>
      place.startsWith('The ') ? key : '$place.$key';

  /// Whole numbers are fine as well, for a version for example.
  String text(String key, {String? orElse}) {
    final value = map[key];
    if (value is num) return '$value';
    if (value is String && value.trim().isNotEmpty) return value.trim();
    if (orElse != null && (value == null || value is String)) return orElse;
    throw ModuleFormatException('The file needs text for "${_placeOf(key)}"');
  }

  Map<String, String> texts(String key) => {
        for (final MapEntry(:key, :value) in _mapAt(key).entries)
          if (value is String || value is num || value is bool) key: '$value',
      };

  Map<String, ValuePath> paths(String key) => {
        for (final MapEntry(key: name, :value) in _mapAt(key).entries)
          name: ValuePath._read(value, '${_placeOf(key)}.$name'),
      };

  Map<String, dynamic> _mapAt(String key) {
    final value = map[key];
    if (value == null) return const {};
    if (value is Map) return Map<String, dynamic>.from(value);
    throw ModuleFormatException('"${_placeOf(key)}" has to be an object');
  }

  _Reader? object(String key) =>
      map[key] == null ? null : _Reader(_mapAt(key), _placeOf(key));

  _Reader needObject(String key) =>
      object(key) ??
      (throw ModuleFormatException('The file needs "${_placeOf(key)}"'));

  List<_Reader> objects(String key) {
    final value = map[key];
    if (value == null) return const [];
    if (value is! List) {
      throw ModuleFormatException('"${_placeOf(key)}" has to be a list');
    }
    return [
      for (final (i, item) in value.indexed)
        if (item is Map)
          _Reader(Map<String, dynamic>.from(item), '${_placeOf(key)}[$i]')
        else
          throw ModuleFormatException(
              '"${_placeOf(key)}[$i]" has to be an object'),
    ];
  }
}
