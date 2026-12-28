// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:collection/collection.dart';

import 'module_credentials.dart';
import 'module_error.dart';
import 'module_http_client.dart';
import 'module_models.dart';
import 'module_trust.dart';

/// Asks the server of a module in the way its file describes.
class ModuleService {
  ModuleService({
    ModuleHttpClient? http,
    ModuleCredentialsStore? credentials,
  })  : _http = http ?? ModuleHttpClient(),
        _credentials = credentials ?? ModuleCredentialsStore();

  final ModuleHttpClient _http;
  final ModuleCredentialsStore _credentials;

  Future<Map<String, String>> resolveValues(
    StarumiModule module,
    Map<String, String> nonSecretValues,
  ) async {
    final merged = Map<String, String>.from(nonSecretValues);
    for (final field in module.askedFields) {
      if (field.secret) {
        final secret = await _credentials.readSecret(
          moduleId: module.id,
          fieldKey: field.key,
        );
        if (secret != null && secret.isNotEmpty) {
          merged[field.key] = secret;
        }
      }
      if (field.required && (merged[field.key] ?? '').trim().isEmpty) {
        throw ModuleErrors.authRequired;
      }
    }

    final configuredBase = (merged['baseUrl'] ?? '').trim();
    final defaultBase = module.source.defaultBaseUrl.trim();
    final base = defaultBase.isNotEmpty &&
            (configuredBase.isEmpty || !module.source.allowCustomBaseUrl)
        ? defaultBase
        : configuredBase;
    merged['baseUrl'] = base.replaceAll(RegExp(r'/+$'), '');

    return merged;
  }

  Future<Map<String, dynamic>> _ask(
    StarumiModule module,
    ModuleRequestSpec spec,
    Map<String, String> values,
  ) async {
    final trust = ModuleTrust.of(values);
    final uri = ModuleHttpClient.buildRequestUri(
      baseUrl: values['baseUrl'] ?? '',
      spec: spec,
      values: values,
      inject: module.auth.inject,
      trust: trust,
    );
    final headers = ModuleHttpClient.buildHeaders(
      spec: spec,
      values: values,
      inject: module.auth.inject,
    );
    try {
      return await _http.trusting(trust).getJsonObject(
            uri.toString(),
            headers: headers,
            timeout: module.source.timeout,
          );
    } on TimeoutException {
      throw ModuleErrors.timedOut;
    }
  }

  /// What is at [path] as text, empty when there is nothing. A list or an
  /// object isn't something to show or to send.
  static String _textAt(Object? json, Object? path) {
    if (path is! String || path.trim().isEmpty) return '';
    return switch (ModuleHttpClient.extractPath(json, path.trim())) {
      final String text => text.trim(),
      final num number => '$number',
      final bool yes => '$yes',
      _ => '',
    };
  }

  static int? _numberAt(Object? json, Object? path) {
    final number = num.tryParse(_textAt(json, path));
    return number == null || number != number.roundToDouble()
        ? null
        : number.toInt();
  }

  static List<Map<String, dynamic>> _itemsAt(Object? json, Object? path) {
    final items = ModuleHttpClient.extractPath(json, path as String?);
    return items is List
        ? items.whereType<Map<String, dynamic>>().toList()
        : const [];
  }

  Future<List<RemoteShowMatch>> searchShows({
    required StarumiModule module,
    required Map<String, String> nonSecretValues,
    required String query,
    int? year,
  }) async {
    final values = await resolveValues(module, nonSecretValues);
    values['query'] = query;
    if (year != null) values['year'] = year.toString();

    final body = await _ask(module, module.requests.search, values);
    final mapping = module.requests.search.mapping;
    final results = <RemoteShowMatch>[];
    for (final item in _itemsAt(body, mapping['itemsPath'])) {
      final id = _textAt(item, mapping['id']);
      final title = _textAt(item, mapping['title']);
      if (id.isEmpty || title.isEmpty) continue;

      results.add(
        RemoteShowMatch(
          moduleId: module.id,
          moduleName: module.name,
          showId: id,
          title: title,
          originalTitle: _textAt(item, mapping['originalTitle']),
          year: _yearIn(_textAt(item, mapping['year'])),
        ),
      );
    }
    return results;
  }

  /// Some libraries write the whole day.
  static int? _yearIn(String text) => int.tryParse(
      RegExp(r'(?:19|20)\d{2}').firstMatch(text)?.group(0) ?? '');

  Future<List<RemoteEpisodeItem>> listEpisodes({
    required StarumiModule module,
    required Map<String, String> nonSecretValues,
    required String showId,
  }) async {
    final values = await resolveValues(module, nonSecretValues);
    values['showId'] = showId;

    final body = await _ask(module, module.requests.episodes, values);
    final mapping = module.requests.episodes.mapping;
    final episodes = <RemoteEpisodeItem>[];
    for (final item in _itemsAt(body, mapping['itemsPath'])) {
      final epId = _textAt(item, mapping['id']);
      if (epId.isEmpty) continue;

      episodes.add(
        RemoteEpisodeItem(
          episodeId: epId,
          title: _textAt(item, mapping['title']),
          season: _numberAt(item, mapping['season']),
          episodeNumber: _numberAt(item, mapping['episode']),
          aired: DateTime.tryParse(_textAt(item, mapping['aired'])),
        ),
      );
    }
    return episodes;
  }

  Future<ResolvedModuleStream> resolveStream({
    required StarumiModule module,
    required Map<String, String> nonSecretValues,
    required String showId,
    required String episodeId,
  }) async {
    final values = await resolveValues(module, nonSecretValues);
    values['showId'] = showId;
    values['episodeId'] = episodeId;

    final body = await _ask(module, module.requests.stream, values);
    final mapping = module.requests.stream.mapping;
    final streamUrl = _streamUrl(module, body, values);
    final isOwn = _isOwn(streamUrl, values);

    final reqHeaders = <String, String>{};

    final headersPath = mapping['headersPath'];
    // An empty path would stand for the whole answer.
    if (headersPath is String && headersPath.trim().isNotEmpty) {
      final dynamicHeaders = ModuleHttpClient.extractPath(body, headersPath);
      if (dynamicHeaders is Map) {
        dynamicHeaders.forEach((k, v) {
          if (v is String || v is num) reqHeaders['$k'] = '$v';
        });
      }
    }

    final mappedHeaders = mapping['headers'];
    if (mappedHeaders is Map<String, dynamic>) {
      mappedHeaders.forEach((k, v) {
        final found = _textAt(body, v);
        reqHeaders[k] = found.isEmpty ? v?.toString() ?? '' : found;
      });
    }
    reqHeaders.removeWhere((k, v) => k.isEmpty || v.isEmpty);

    final subtitles = <ModuleSubtitleTrack>[];
    final subPath = mapping['subtitlesPath'];
    if (subPath is String && subPath.trim().isNotEmpty) {
      for (final sub in _itemsAt(body, subPath)) {
        final found = _subtitleUrl(module, body, sub, values);
        if (found.isEmpty) continue;
        final subUrl = _withSignIn(module, _absolute(found, values), values);
        // The player asks for them with the same headers as for the video, so
        // they would take the sign-in to another server.
        if (isOwn && !_isOwn(subUrl, values)) continue;
        subtitles.add(
          ModuleSubtitleTrack(
            url: subUrl,
            language: _textAt(sub, mapping['subtitleLang']),
            label: _textAt(sub, mapping['subtitleLabel']),
          ),
        );
      }
    }

    return ResolvedModuleStream(
      moduleId: module.id,
      moduleName: module.name,
      streamUrl: streamUrl,
      headers: {
        ...ModuleHttpClient.cleanHeaders(reqHeaders),
        // Nobody else gets to see what the module's own server is told.
        if (isOwn) ..._signInHeaders(module, values),
      },
      subtitles: subtitles,
    );
  }

  /// Makes sure that the video is there, and finds out where it is in the end.
  Future<ResolvedModuleStream> locateStream({
    required StarumiModule module,
    required Map<String, String> nonSecretValues,
    required ResolvedModuleStream stream,
  }) async {
    final values = await resolveValues(module, nonSecretValues);
    final isOwn = _isOwn(stream.streamUrl, values);
    final known = _signInHeaders(module, values);
    final signIn = <String, String>{}, headers = <String, String>{};
    stream.headers.forEach(
        (k, v) => (isOwn && known[k] == v ? signIn : headers)[k] = v);
    try {
      final video = await _http.trusting(ModuleTrust.of(values)).locate(
            stream.streamUrl,
            signIn: signIn,
            headers: headers,
            // The disk with the video may have to wake up first.
            timeout: module.source.timeout * 3,
          );
      return ResolvedModuleStream(
        moduleId: stream.moduleId,
        moduleName: stream.moduleName,
        streamUrl: video.url,
        headers: video.headers,
        subtitles: stream.subtitles,
      );
    } on ModuleException catch (e) {
      if (e.isMissing) throw ModuleErrors.videoMissing;
      if (isOwn || !e.needsSignIn) rethrow;
      // It says nothing about the sign-in at the module's own server.
      throw ModuleException(
        'The video is on another server, ${Uri.parse(stream.streamUrl).host}, '
        'which doesn\'t let Starumi have it.',
        code: 'refused',
      );
    }
  }

  /// What the server wants to see with the video as well. The answer is no
  /// JSON this time.
  static Map<String, String> _signInHeaders(
    StarumiModule module,
    Map<String, String> values,
  ) =>
      ModuleHttpClient.buildHeaders(
        spec: module.requests.stream,
        values: values,
        inject: module.auth.inject,
      )..removeWhere((name, _) =>
          const {'accept', 'content-type'}.contains(name.toLowerCase()));

  /// Where Jellyfin and Emby say on which disk of the server a video is. The
  /// format was first written down with an example that takes this for the
  /// address of the video, but they hand it out somewhere else.
  static const _onDisk = 'MediaSources[0].Path';

  /// Normally the module says where the address is in the answer. With names in
  /// braces it is the address itself, since many servers hand out their videos
  /// without saying where.
  static String _streamUrl(
    StarumiModule module,
    Map<String, dynamic> body,
    Map<String, String> values,
  ) {
    final rule = '${module.requests.stream.mapping['url'] ?? ''}'.trim();
    final names = ModuleHttpClient.namesIn(rule).toSet();
    var url = names.isEmpty ? _textAt(body, rule) : '';
    if (names.isNotEmpty &&
        names.every((name) => (values[name] ?? '').isNotEmpty)) {
      url = _fillAddress(rule, values);
    }
    if (rule == _onDisk && !url.startsWith(RegExp('https?://'))) {
      url = _itemsAt(body, 'MediaSources').isEmpty
          ? ''
          : _fillAddress(
              '/Videos/{{episodeId}}/stream?static=true&mediaSourceId='
              '{{source}}',
              {...values, 'source': _textAt(body, 'MediaSources[0].Id')},
            );
    }
    if (url.isEmpty) throw ModuleErrors.noVideo;

    url = _absolute(url, values);
    ModuleHttpClient.validateUrl(url, trust: ModuleTrust.of(values));
    if (!_isOwn(url, values) &&
        module.auth.fields.any((field) =>
            field.key != ModuleAuthField.baseUrl && names.contains(field.key))) {
      throw ModuleErrors.leaksSignIn;
    }
    return _withSignIn(module, url, values);
  }

  /// Jellyfin and Emby only say where subtitles are when they have prepared
  /// them. Those that lie beside a video are at the usual place all the same.
  /// Those inside of it come with the video.
  static String _subtitleUrl(
    StarumiModule module,
    Map<String, dynamic> body,
    Map<String, dynamic> subtitle,
    Map<String, String> values,
  ) {
    final rule = module.requests.stream.mapping['subtitleUrl'];
    final found = _textAt(subtitle, rule);
    if (found.isNotEmpty || rule != 'DeliveryUrl') return found;
    if (subtitle
        case {
          'Type': 'Subtitle',
          'IsExternal': true,
          'IsTextSubtitleStream': true,
          'Index': final int index,
          'Codec': final String codec,
        }) {
      return _fillAddress(
        '/Videos/{{episodeId}}/{{source}}/Subtitles/$index/Stream.$codec',
        {...values, 'source': _textAt(body, 'MediaSources[0].Id')},
      );
    }
    return '';
  }

  /// A whole address at the beginning, such as that of the server, is already
  /// the way it has to be.
  static String _fillAddress(String template, Map<String, String> values) {
    final end =
        RegExp(r'^\{\{[^}]+\}\}').firstMatch(template)?.end ?? 0;
    return ModuleHttpClient.fillIn(template.substring(0, end), values) +
        ModuleHttpClient.fillIn(template.substring(end), values,
            encode: ModuleHttpClient.encodeInPath);
  }

  /// Without a server, an address goes on from that of the module.
  static String _absolute(String url, Map<String, String> values) {
    if (url.startsWith('//')) return 'https:$url';
    if (url.contains(RegExp(r'^[A-Za-z][A-Za-z0-9+.-]*://'))) return url;
    return '${values['baseUrl']}${url.startsWith('/') ? '' : '/'}$url';
  }

  static bool _isOwn(String url, Map<String, String> values) {
    final uri = Uri.tryParse(url);
    final base = Uri.tryParse(values['baseUrl'] ?? '');
    return uri != null &&
        base != null &&
        uri.isScheme(base.scheme) &&
        uri.host == base.host &&
        uri.port == base.port;
  }

  /// A sign-in that is part of the address has to be in this one as well, if it
  /// is one of the module's own server.
  static String _withSignIn(
    StarumiModule module,
    String url,
    Map<String, String> values,
  ) {
    final inject = module.auth.inject;
    final value = values[inject?.fieldKey] ?? '';
    if (inject == null ||
        inject.location != 'query' ||
        value.isEmpty ||
        !_isOwn(url, values) ||
        Uri.parse(url).queryParameters.containsKey(inject.name)) {
      return url;
    }
    return '$url${url.contains('?') ? '&' : '?'}'
        '${Uri.encodeQueryComponent(inject.name)}='
        '${Uri.encodeQueryComponent('${inject.prefix}$value')}';
  }

  static List<RemoteShowMatch> rankMatches(
    List<RemoteShowMatch> matches, {
    required String targetTitle,
    int? targetYear,
  }) {
    final normTarget = _normalise(targetTitle);
    if (normTarget.isEmpty) return const [];
    final scored = matches.map((m) {
      var score = 0;
      final normCandidate = _normalise(m.title);
      if (normCandidate == normTarget) {
        score += 100;
      } else if (normCandidate.isNotEmpty &&
          (normCandidate.contains(normTarget) ||
              normTarget.contains(normCandidate))) {
        score += 50;
      }
      if (score > 0 && targetYear != null && m.year != null) {
        if (m.year == targetYear) {
          score += 30;
        } else if ((m.year! - targetYear).abs() == 1) {
          score += 10;
        }
      }
      return (match: m, score: score);
    }).toList();
    // Those that fit the same stay in the order of the server.
    mergeSort(scored, compare: (a, b) => b.score.compareTo(a.score));

    return scored.where((entry) => entry.score > 0).map((e) => e.match).toList();
  }

  /// Letters of every language, or all Japanese titles would be the same.
  static String _normalise(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
