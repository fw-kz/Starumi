/// The second way to write a module. It says the same as the first in other
/// words: `auth` for `signIn`, `search` for `find`, `stream` for `play`, and
/// names in two pairs of braces. `docs/MODULES.md` has all of them side by side.
library;

import 'package:kazumi/services/modules/module_definition.dart';

/// Puts a module of the second format into the words of the first, so that the
/// rest of the app only has to know that one.
abstract final class SecondFormat {
  static const _versions = {1, 2};

  /// Such a file doesn't say what it is, but its requests have other names.
  static bool isOne(Object? json) => switch (json) {
        {'requests': {'search': Map _, 'stream': Map _}} =>
          !json.containsKey('format'),
        _ => false,
      };

  static Map<String, dynamic> translate(Object? json) {
    final file = _mapOf(json);
    if (!_versions.contains(file['formatVersion'])) {
      throw const ModuleFormatException(
          'This module was made for a newer version of Starumi');
    }
    final source = _mapOf(file['source']);
    final auth = _mapOf(file['auth']);
    final requests = _mapOf(file['requests']);
    final fields = _fieldsOf(auth, source);
    final address = '${source['defaultBaseUrl'] ?? ''}'.trim();
    final isEntered = fields.any((field) => field['key'] == _address);
    final host = Uri.tryParse(address)?.host ?? '';

    final inject = _mapOf(auth['inject']);
    final given = {
      if ('${inject['name'] ?? ''}'.isNotEmpty)
        '${inject['name']}':
            '${inject['prefix'] ?? ''}{${_nameOf('${inject['fieldKey']}')}}',
    };
    final isInQuery = inject['location'] == 'query';

    Map<String, dynamic> requestOf(String name) {
      final request = _mapOf(requests[name]);
      final path = _text(request['path']);
      return {
        'method': ?request['method'],
        'path': path.startsWith('/') || path.contains('://') ? path : '/$path',
        'query': {
          for (final MapEntry(:key, :value) in _mapOf(request['query']).entries)
            key: _text(value),
          if (isInQuery) ...given,
        },
        'headers': {
          for (final MapEntry(:key, :value)
              in _mapOf(request['headers']).entries)
            key: _text(value),
        },
        'body': ?_body(request['body']),
        'form': ?_body(request['form']),
      };
    }

    Map<String, dynamic> listOf(String name) {
      final mapping = _mapOf(_mapOf(requests[name])['mapping']);
      return {
        ...requestOf(name),
        'items': _path(mapping['itemsPath']),
        'fields': {
          for (final MapEntry(:key, :value) in mapping.entries)
            if (key != 'itemsPath' && _path(value).isNotEmpty)
              key == 'episode' ? 'number' : key: _path(value),
        },
      };
    }

    final stream = _mapOf(_mapOf(requests['stream'])['mapping']);
    var url = '${stream['url'] ?? ''}'.trim();
    if (url.isEmpty) {
      throw const ModuleFormatException('The file needs text for '
          '"requests.stream.mapping.url"');
    }
    if (url == _onDisk) url = '/Videos/{{episodeId}}/stream?static=true';
    // It normally says where the address is in the answer. With names in it,
    // it is the address.
    final isAddress = url.contains('{{');
    final subtitles = _path(stream['subtitleUrl']);
    return {
      'format': ModuleDefinition.format,
      'formatVersion': ModuleDefinition.formatVersion,
      for (final key in const [
        'id',
        'name',
        'version',
        'author',
        'description',
        'icon',
        'testTitle',
      ])
        key: ?file[key],
      if (file['version'] == null) 'version': '1.0',
      if (file['author'] == null) 'author': 'Unknown',
      'server': switch (host) {
        _ when !isEntered => host,
        '' => 'The server you enter',
        _ => '$host, or the server you enter',
      },
      'baseUrl': isEntered ? '{$_address}' : address,
      'timeout': ?source['timeoutSeconds'],
      if (fields.isNotEmpty) 'signIn': {'fields': fields},
      if (!isInQuery) 'headers': given,
      'requests': {
        'find': listOf('search'),
        if (requests['episodes'] != null) 'episodes': listOf('episodes'),
        'play': {
          ...requestOf('stream'),
          if (!isAddress) 'keep': {'address': _path(url)},
          'address': isAddress ? _text(url) : '{play.address}',
          if (subtitles.isNotEmpty)
            'subtitles': {
              'items': _path(stream['subtitlesPath']),
              'fields': {
                'address': subtitles,
                'language': ?stream['subtitleLang'],
                'label': ?stream['subtitleLabel'],
              },
              'address': '{subtitle.address}',
            },
        },
      },
    };
  }

  /// What the address of the server is called.
  static const _address = 'baseUrl';

  /// The format was first written down with an example for Jellyfin that takes
  /// this for the address of the video. It says where the file is on the disk of
  /// the server. Jellyfin and Emby hand it out somewhere else.
  static const _onDisk = 'MediaSources[0].Path';

  static List<Map<String, dynamic>> _fieldsOf(
      Map<String, dynamic> auth, Map<String, dynamic> source) {
    final address = '${source['defaultBaseUrl'] ?? ''}'.trim();
    final isFixed = address.isNotEmpty && source['allowCustomBaseUrl'] == false;
    final given = auth['fields'];
    final fields = [
      for (final field in given is List ? given : const [])
        if (_mapOf(field) case final field
            when '${field['key'] ?? ''}'.isNotEmpty)
          {
            'key': _nameOf('${field['key']}'),
            'label': field['label'] ?? field['key'],
            'type': switch (field['key']) {
              _address => 'url',
              _ when field['secret'] == true => 'token',
              _ => 'text',
            },
            'required': field['key'] == _address || field['required'] == true,
            'help': ?field['help'],
            if (field['key'] == _address && address.isNotEmpty)
              'default': address,
          },
    ];
    if (isFixed) fields.removeWhere((field) => field['key'] == _address);
    return [
      // Without an address there is nobody to ask.
      if (address.isEmpty && !fields.any((field) => field['key'] == _address))
        {'key': _address, 'label': 'Server address', 'type': 'url'},
      ...fields,
    ];
  }

  static const _names = {
    'query': 'title',
    'showId': 'show.id',
    'episodeId': 'episode.id',
  };

  /// The first format has fewer letters for a name.
  static String _nameOf(String name) =>
      name.trim().replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_');

  /// `{{auth.token}}` becomes `{token}`, and `{{showId}}` becomes `{show.id}`.
  static String _text(Object? text) => '${text ?? ''}'
      .trim()
      .replaceAllMapped(RegExp(r'\{\{([^{}]*)\}\}'), (match) {
        final name = match.group(1)!.trim();
        return '{${_names[name] ?? _nameOf(name.replaceFirst('auth.', ''))}}';
      });

  static Object? _body(Object? body) => switch (body) {
        final String text => _text(text),
        final Map map => {
            for (final MapEntry(:key, :value) in map.entries)
              '$key': _body(value),
          },
        final List list => [for (final value in list) _body(value)],
        _ => body,
      };

  /// The whole answer is an empty path.
  static String _path(Object? path) =>
      path is String && path != '@self' ? path.trim() : '';

  static Map<String, dynamic> _mapOf(Object? json) =>
      json is Map ? Map<String, dynamic>.from(json) : const {};
}
