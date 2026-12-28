// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'module_error.dart';
import 'module_models.dart';

class ModuleHttpClient {
  ModuleHttpClient({
    this.timeout = const Duration(seconds: 12),
    HttpClient? client,
  }) : _client = client ?? HttpClient() {
    _client.connectionTimeout = timeout;
  }

  final Duration timeout;
  final HttpClient _client;

  static void validateUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw ModuleErrors.invalidUrl;
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'https') return;
    if (scheme == 'http' && isHomeNetworkHost(uri.host)) return;
    throw ModuleErrors.insecureRemoteUrl;
  }

  static bool isHomeNetworkHost(String host) {
    final h = host.toLowerCase().trim();
    if (h == 'localhost' || h == '127.0.0.1' || h == '::1' || h == '[::1]') {
      return true;
    }
    if (h.endsWith('.local') || h.endsWith('.lan') || h.endsWith('.home')) {
      return true;
    }
    final parts = h.split('.');
    if (parts.length == 4) {
      final octets = parts.map(int.tryParse).toList();
      if (octets.every((o) => o != null && o >= 0 && o <= 255)) {
        final a = octets[0]!;
        final b = octets[1]!;
        if (a == 10) return true;
        if (a == 192 && b == 168) return true;
        if (a == 172 && b >= 16 && b <= 31) return true;
      }
    }
    return false;
  }

  Future<Map<String, dynamic>> getJsonObject(
    String rawUrl, {
    Map<String, String> headers = const {},
    Duration? timeout,
  }) async {
    validateUrl(rawUrl);
    final uri = Uri.parse(rawUrl);
    final effectiveTimeout = timeout ?? this.timeout;

    try {
      final req = await _client.openUrl('GET', uri).timeout(effectiveTimeout);
      headers.forEach((k, v) {
        if (k.isNotEmpty && v.isNotEmpty) {
          req.headers.set(k, v);
        }
      });
      final res = await req.close().timeout(effectiveTimeout);
      final body =
          await res.transform(utf8.decoder).join().timeout(effectiveTimeout);

      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw ModuleErrors.httpStatus(res.statusCode);
      }

      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw ModuleErrors.invalidJson;
      }
      return decoded;
    } on ModuleException {
      rethrow;
    } on TimeoutException {
      throw ModuleErrors.timedOut;
    } on FormatException {
      throw ModuleErrors.invalidJson;
    } on SocketException {
      throw ModuleErrors.networkFailure;
    } on HandshakeException {
      throw ModuleErrors.networkFailure;
    } catch (_) {
      throw ModuleErrors.networkFailure;
    }
  }

  static Uri buildRequestUri({
    required String baseUrl,
    required ModuleRequestSpec spec,
    required Map<String, String> values,
    ModuleAuthInject? inject,
  }) {
    final trimmedBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    validateUrl(trimmedBase);

    var path = spec.path.trim();
    if (!path.startsWith('/')) path = '/$path';
    path = _replacePlaceholders(path, values);

    final queryParams = <String, String>{};
    spec.query.forEach((k, v) {
      queryParams[k] = _replacePlaceholders(v, values);
    });

    if (inject != null && inject.location == 'query') {
      final secretOrVal = values[inject.fieldKey] ?? '';
      if (secretOrVal.isNotEmpty) {
        queryParams[inject.name] = '${inject.prefix}$secretOrVal';
      }
    }

    final baseUri = Uri.parse(trimmedBase);
    final combinedPath = '${baseUri.path}$path'.replaceAll(RegExp(r'//+'), '/');
    return baseUri.replace(
      path: combinedPath,
      queryParameters: queryParams.isEmpty ? null : queryParams,
    );
  }

  static Map<String, String> buildHeaders({
    required ModuleRequestSpec spec,
    required Map<String, String> values,
    ModuleAuthInject? inject,
  }) {
    final out = <String, String>{};
    spec.headers.forEach((k, v) {
      out[k] = _replacePlaceholders(v, values);
    });
    if (inject != null && inject.location == 'header') {
      final secretOrVal = values[inject.fieldKey] ?? '';
      if (secretOrVal.isNotEmpty) {
        out[inject.name] = '${inject.prefix}$secretOrVal';
      }
    }
    return out;
  }

  static String _replacePlaceholders(
    String template,
    Map<String, String> values,
  ) {
    return template.replaceAllMapped(RegExp(r'\{\{([^}]+)\}\}'), (match) {
      final key = match.group(1)!.trim();
      if (key.startsWith('auth.')) {
        return values[key.substring(5)] ?? '';
      }
      return values[key] ?? '';
    });
  }

  static dynamic extractPath(dynamic root, String? path) {
    if (path == null || path.isEmpty || path == '@self') return root;
    var current = root;
    final tokenPattern = RegExp(r'([^\[\].]+)|\[(\d+)\]');
    for (final match in tokenPattern.allMatches(path)) {
      if (current == null) return null;
      final prop = match.group(1);
      final idxStr = match.group(2);
      if (prop != null) {
        if (current is Map<String, dynamic>) {
          current = current[prop];
        } else {
          return null;
        }
      } else if (idxStr != null) {
        final idx = int.tryParse(idxStr);
        if (idx != null && current is List && idx >= 0 && idx < current.length) {
          current = current[idx];
        } else {
          return null;
        }
      }
    }
    return current;
  }

  void close() => _client.close();
}
