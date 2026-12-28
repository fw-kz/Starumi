// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'module_credentials.dart';
import 'module_error.dart';
import 'module_http_client.dart';
import 'module_models.dart';

class ModuleService {
  ModuleService({
    ModuleHttpClient? http,
    ModuleCredentialsStore? credentials,
  })  : _http = http ?? ModuleHttpClient(),
        _credentials = credentials ?? ModuleCredentialsStore();

  final ModuleHttpClient _http;
  final ModuleCredentialsStore _credentials;

  Future<Map<String, dynamic>> _getJson(
    String url, {
    required Map<String, String> headers,
    required Duration timeout,
  }) async {
    try {
      return await _http.getJsonObject(url, headers: headers, timeout: timeout);
    } on TimeoutException {
      throw ModuleErrors.timedOut;
    }
  }

  Future<Map<String, String>> resolveValues(
    StarumiModule module,
    Map<String, String> nonSecretValues,
  ) async {
    final merged = Map<String, String>.from(nonSecretValues);
    for (final field in module.auth.fields) {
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
    if (!module.source.allowCustomBaseUrl && defaultBase.isNotEmpty) {
      merged['baseUrl'] = defaultBase;
    } else if (configuredBase.isEmpty && defaultBase.isNotEmpty) {
      merged['baseUrl'] = defaultBase;
    }

    return merged;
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

    final baseUrl = values['baseUrl'] ?? '';
    final uri = ModuleHttpClient.buildRequestUri(
      baseUrl: baseUrl,
      spec: module.requests.search,
      values: values,
      inject: module.auth.inject,
    );
    final headers = ModuleHttpClient.buildHeaders(
      spec: module.requests.search,
      values: values,
      inject: module.auth.inject,
    );

    final body = await _getJson(
      uri.toString(),
      headers: headers,
      timeout: module.source.timeout,
    );
    final mapping = module.requests.search.mapping;
    final rawItems = ModuleHttpClient.extractPath(
      body,
      mapping['itemsPath'] as String?,
    );
    if (rawItems is! List) return const [];

    final results = <RemoteShowMatch>[];
    for (final item in rawItems) {
      if (item is! Map<String, dynamic>) continue;
      final id = ModuleHttpClient.extractPath(item, mapping['id'] as String?)
              ?.toString() ??
          '';
      final title =
          ModuleHttpClient.extractPath(item, mapping['title'] as String?)
                  ?.toString() ??
              '';
      if (id.isEmpty || title.isEmpty) continue;

      final rawYear = ModuleHttpClient.extractPath(
        item,
        mapping['year'] as String?,
      );
      final parsedYear = rawYear is int
          ? rawYear
          : int.tryParse(rawYear?.toString() ?? '');

      results.add(
        RemoteShowMatch(
          moduleId: module.id,
          moduleName: module.name,
          showId: id,
          title: title,
          year: parsedYear,
        ),
      );
    }
    return results;
  }

  Future<List<RemoteEpisodeItem>> listEpisodes({
    required StarumiModule module,
    required Map<String, String> nonSecretValues,
    required String showId,
  }) async {
    final values = await resolveValues(module, nonSecretValues);
    values['showId'] = showId;

    final baseUrl = values['baseUrl'] ?? '';
    final uri = ModuleHttpClient.buildRequestUri(
      baseUrl: baseUrl,
      spec: module.requests.episodes,
      values: values,
      inject: module.auth.inject,
    );
    final headers = ModuleHttpClient.buildHeaders(
      spec: module.requests.episodes,
      values: values,
      inject: module.auth.inject,
    );

    final body = await _getJson(
      uri.toString(),
      headers: headers,
      timeout: module.source.timeout,
    );
    final mapping = module.requests.episodes.mapping;
    final rawItems = ModuleHttpClient.extractPath(
      body,
      mapping['itemsPath'] as String?,
    );
    if (rawItems is! List) return const [];

    final episodes = <RemoteEpisodeItem>[];
    for (final item in rawItems) {
      if (item is! Map<String, dynamic>) continue;
      final epId = ModuleHttpClient.extractPath(item, mapping['id'] as String?)
              ?.toString() ??
          '';
      if (epId.isEmpty) continue;

      final title =
          ModuleHttpClient.extractPath(item, mapping['title'] as String?)
                  ?.toString() ??
              'Episode';
      final rawSeason = ModuleHttpClient.extractPath(
        item,
        mapping['season'] as String?,
      );
      final rawEp = ModuleHttpClient.extractPath(
        item,
        mapping['episode'] as String?,
      );

      episodes.add(
        RemoteEpisodeItem(
          episodeId: epId,
          title: title,
          season: rawSeason is int
              ? rawSeason
              : int.tryParse(rawSeason?.toString() ?? ''),
          episodeNumber: rawEp is int
              ? rawEp
              : int.tryParse(rawEp?.toString() ?? ''),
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

    final baseUrl = values['baseUrl'] ?? '';
    final uri = ModuleHttpClient.buildRequestUri(
      baseUrl: baseUrl,
      spec: module.requests.stream,
      values: values,
      inject: module.auth.inject,
    );
    final headers = ModuleHttpClient.buildHeaders(
      spec: module.requests.stream,
      values: values,
      inject: module.auth.inject,
    );

    final body = await _getJson(
      uri.toString(),
      headers: headers,
      timeout: module.source.timeout,
    );
    final mapping = module.requests.stream.mapping;
    final streamUrl =
        ModuleHttpClient.extractPath(body, mapping['url'] as String?)
                ?.toString() ??
            '';
    if (streamUrl.isEmpty) {
      throw const ModuleException('No video address was found for this episode.');
    }

    final reqHeaders = Map<String, String>.from(headers);

    final headersPath = mapping['headersPath'] as String?;
    final dynamicHeaders = ModuleHttpClient.extractPath(body, headersPath);
    if (dynamicHeaders is Map) {
      dynamicHeaders.forEach((k, v) {
        final key = k?.toString() ?? '';
        final val = v?.toString() ?? '';
        if (key.isNotEmpty && val.isNotEmpty) {
          reqHeaders[key] = val;
        }
      });
    }

    final mappedHeaders = mapping['headers'];
    if (mappedHeaders is Map<String, dynamic>) {
      mappedHeaders.forEach((k, v) {
        final val = ModuleHttpClient.extractPath(body, v?.toString())
                ?.toString() ??
            v?.toString() ??
            '';
        if (k.isNotEmpty && val.isNotEmpty) {
          reqHeaders[k] = val;
        }
      });
    }

    final subtitles = <ModuleSubtitleTrack>[];
    final subPath = mapping['subtitlesPath'] as String?;
    final rawSubs = ModuleHttpClient.extractPath(body, subPath);
    if (rawSubs is List) {
      for (final sub in rawSubs) {
        if (sub is! Map<String, dynamic>) continue;
        final subUrl = ModuleHttpClient.extractPath(
                  sub,
                  mapping['subtitleUrl'] as String?,
                )?.toString() ??
            '';
        if (subUrl.isEmpty) continue;
        subtitles.add(
          ModuleSubtitleTrack(
            url: subUrl,
            language: ModuleHttpClient.extractPath(
              sub,
              mapping['subtitleLang'] as String?,
            )?.toString(),
            label: ModuleHttpClient.extractPath(
              sub,
              mapping['subtitleLabel'] as String?,
            )?.toString(),
          ),
        );
      }
    }

    return ResolvedModuleStream(
      moduleId: module.id,
      moduleName: module.name,
      streamUrl: streamUrl,
      headers: reqHeaders,
      subtitles: subtitles,
    );
  }

  static List<RemoteShowMatch> rankMatches(
    List<RemoteShowMatch> matches, {
    required String targetTitle,
    int? targetYear,
  }) {
    final normTarget = _normalise(targetTitle);
    final scored = matches.map((m) {
      var score = 0;
      final normCandidate = _normalise(m.title);
      if (normCandidate == normTarget) {
        score += 100;
      } else if (normCandidate.contains(normTarget) ||
          normTarget.contains(normCandidate)) {
        score += 50;
      }
      if (targetYear != null && m.year != null) {
        if (m.year == targetYear) {
          score += 30;
        } else if ((m.year! - targetYear).abs() == 1) {
          score += 10;
        }
      }
      return (match: m, score: score);
    }).toList()
      ..sort((a, b) => b.score.compareTo(a.score));

    return scored.where((entry) => entry.score > 0).map((e) => e.match).toList();
  }

  static String _normalise(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
