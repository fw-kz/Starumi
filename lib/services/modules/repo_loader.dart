// SPDX-License-Identifier: GPL-3.0-or-later

import 'module_error.dart';
import 'module_http_client.dart';
import 'module_models.dart';

class RepoLoader {
  RepoLoader({ModuleHttpClient? http}) : _http = http ?? ModuleHttpClient();

  final ModuleHttpClient _http;
  static const supportedFormatVersions = <int>{1, 2};

  Future<ModuleRepositoryManifest> loadRepository(
    String repoUrl, {
    Duration? timeout,
  }) async {
    final json = await _http.getJsonObject(repoUrl, timeout: timeout);
    final manifest = ModuleRepositoryManifest.fromJson(json);
    for (final entry in manifest.modules) {
      ModuleHttpClient.validateUrl(entry.url);
    }
    return manifest;
  }

  Future<StarumiModule> fetchModuleFromUrl(
    String moduleUrl, {
    Duration? timeout,
  }) async {
    final json = await _http.getJsonObject(moduleUrl, timeout: timeout);
    return parseModuleJson(json, sourceUrl: moduleUrl);
  }

  StarumiModule parseModuleJson(
    Map<String, dynamic> json, {
    String? sourceUrl,
  }) {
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

    return module;
  }
}
