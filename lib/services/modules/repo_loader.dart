// SPDX-License-Identifier: GPL-3.0-or-later

import 'module_error.dart';
import 'module_http_client.dart';
import 'module_models.dart';

/// Reads modules, and lists of them, from a link or a file.
class RepoLoader {
  RepoLoader({ModuleHttpClient? http}) : _http = http ?? ModuleHttpClient();

  final ModuleHttpClient _http;
  static const supportedFormatVersions = <int>{1, 2};

  /// Either a [StarumiModule] or a [ModuleRepositoryManifest], whichever is at
  /// [url].
  Future<Object> load(String url, {Duration? timeout}) async {
    final file = fileOf(url);
    return parse(await _getJson(file, timeout), url: file);
  }

  /// The same for what was in a file.
  Object parse(Map<String, dynamic> json, {String? url}) =>
      ModuleRepositoryManifest.isOne(json)
          ? parseRepositoryJson(json, url: url)
          : parseModuleJson(json, sourceUrl: url);

  Future<ModuleRepositoryManifest> loadRepository(
    String repoUrl, {
    Duration? timeout,
  }) async =>
      switch (await load(repoUrl, timeout: timeout)) {
        final ModuleRepositoryManifest manifest => manifest,
        _ => throw const ModuleException(
            'There is no list of modules at this address any more.',
            code: 'no_list'),
      };

  Future<StarumiModule> fetchModuleFromUrl(
    String moduleUrl, {
    Duration? timeout,
  }) async =>
      switch (await load(moduleUrl, timeout: timeout)) {
        final StarumiModule module => module,
        _ => throw ModuleErrors.missingFields,
      };

  Future<Map<String, dynamic>> _getJson(String url, Duration? timeout) async {
    try {
      return await _http.getJsonObject(url, timeout: timeout);
    } on ModuleException catch (e) {
      if (!e.isMissing) rethrow;
      throw const ModuleException('There is nothing at this address.',
          code: 'http_404');
    }
  }

  /// One entry that can't be used doesn't take the others away.
  ModuleRepositoryManifest parseRepositoryJson(
    Map<String, dynamic> json, {
    String? url,
  }) {
    final ModuleRepositoryManifest manifest;
    try {
      manifest = ModuleRepositoryManifest.fromJson(json, url: url);
    } catch (_) {
      throw ModuleErrors.missingFields;
    }
    bool isUsable(ModuleRepoEntry entry) {
      try {
        ModuleHttpClient.validateUrl(entry.url);
        return true;
      } on ModuleException {
        return false;
      }
    }

    return ModuleRepositoryManifest(
      name: manifest.name,
      author: manifest.author,
      modules: manifest.modules.where(isUsable).toList(),
      url: url,
    );
  }

  StarumiModule parseModuleJson(
    Map<String, dynamic> json, {
    String? sourceUrl,
  }) {
    if (json['format'] == 'starumi.module') {
      throw const ModuleException(
        'This module is in the format of Starumi 0.8.3, which this version '
        'doesn\'t read.',
        code: 'unsupported_format',
      );
    }
    final StarumiModule module;
    try {
      module = StarumiModule.fromJson(json, sourceUrl: sourceUrl);
    } catch (_) {
      throw ModuleErrors.missingFields;
    }

    if (!supportedFormatVersions.contains(module.formatVersion)) {
      throw ModuleErrors.unsupportedFormat;
    }

    if (module.source.defaultBaseUrl.isNotEmpty) {
      ModuleHttpClient.validateUrl(module.source.defaultBaseUrl);
    }

    // Without these nothing would ever be found, and nobody would know why.
    final ModuleRequests(:search, :episodes, :stream) = module.requests;
    for (final (request, names) in [
      (search, const ['id', 'title']),
      (episodes, const ['id']),
      (stream, const ['url']),
    ]) {
      for (final name in names) {
        final path = request.mapping[name];
        if (path is! String || path.trim().isEmpty) {
          throw ModuleErrors.missingFields;
        }
      }
    }

    return module;
  }

  /// On GitHub people copy the address of the page that shows a file.
  static String fileOf(String url) {
    final uri = Uri.tryParse(url.trim());
    final parts = uri?.pathSegments ?? const <String>[];
    if (uri?.host != 'github.com' ||
        parts.length < 5 ||
        !const {'blob', 'raw'}.contains(parts[2])) {
      return url.trim();
    }
    return Uri(
      scheme: 'https',
      host: 'raw.githubusercontent.com',
      pathSegments: [parts[0], parts[1], ...parts.skip(3)],
    ).toString();
  }

  /// Whether [version] comes after [than], such as 1.10 after 1.9.
  static bool isNewer(String version, String than) {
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
}
