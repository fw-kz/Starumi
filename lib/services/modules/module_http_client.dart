// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'module_error.dart';
import 'module_models.dart';
import 'module_trust.dart';

/// Asks the server of a module. No address is ever logged, since it may have
/// a token in it.
class ModuleHttpClient {
  ModuleHttpClient({
    this.timeout = const Duration(seconds: 12),
    HttpClient Function()? createClient,
    this.trust,
    this.isSigningIn = false,
  }) : _createClient = createClient ?? HttpClient.new;

  final Duration timeout;
  final HttpClient Function() _createClient;

  /// What people have decided about the server, if they had to.
  final ModuleTrust? trust;

  /// Whether somebody is there to decide it now.
  final bool isSigningIn;

  /// What is longer isn't an answer for a module. It could be a whole video.
  static const maxLength = 8 * 1024 * 1024;
  static const _maxRedirects = 5;

  /// The same for a server about which something was decided.
  ModuleHttpClient trusting(ModuleTrust? trust) => trust == null
      ? this
      : ModuleHttpClient(
          timeout: timeout,
          createClient: _createClient,
          trust: trust,
          isSigningIn: isSigningIn,
        );

  /// The same for while somebody signs in.
  ModuleHttpClient signingIn() => ModuleHttpClient(
        timeout: timeout,
        createClient: _createClient,
        trust: trust,
        isSigningIn: true,
      );

  static void validateUrl(String rawUrl, {ModuleTrust? trust}) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw ModuleErrors.invalidUrl;
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'https') return;
    if (scheme == 'http' && isHomeNetworkHost(uri.host)) return;
    if (trust?.allows(uri) ?? false) return;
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

  /// Reads a link the way people type it. Without a beginning it gets https://,
  /// or http:// at home, where few servers have a certificate.
  static Uri readLink(String text) {
    final typed = text.trim();
    if (typed.isEmpty || typed.contains(RegExp(r'\s'))) {
      throw ModuleErrors.invalidUrl;
    }
    final isNamed = typed.contains('://');
    final uri = Uri.tryParse(isNamed ? typed : 'https://$typed');
    if (uri == null ||
        uri.host.isEmpty ||
        !const {'http', 'https'}.contains(uri.scheme)) {
      throw ModuleErrors.invalidUrl;
    }
    return isNamed || !isHomeNetworkHost(uri.host)
        ? uri
        : uri.replace(scheme: 'http');
  }

  /// The same for the address of a server, which is often copied from a browser
  /// together with the page that was open. Away from home it gets https:// even
  /// when somebody typed http://, unless [trust] allows that.
  static String serverAddress(String text, {ModuleTrust? trust}) {
    final uri = readLink(text);
    Uri address(String scheme) => Uri(
          scheme: scheme,
          host: uri.host,
          port: uri.hasPort ? uri.port : null,
          path: uri.path
              .replaceFirst(RegExp(r'/web(?:/.*)?$'), '')
              .replaceFirst(RegExp(r'/+$'), ''),
        );
    final plain = address('http');
    final mayBePlain = (trust?.allows(plain) ?? false) ||
        uri.isScheme('http') && isHomeNetworkHost(uri.host);
    return '${mayBePlain ? plain : address('https')}';
  }

  Future<Map<String, dynamic>> getJsonObject(
    String rawUrl, {
    Map<String, String> headers = const {},
    Duration? timeout,
  }) {
    final effectiveTimeout = timeout ?? this.timeout;
    return _ask(
      rawUrl,
      signIn: headers,
      timeout: effectiveTimeout,
      read: (response, _, _) async {
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw ModuleErrors.httpStatus(response.statusCode);
        }
        final bytes = <int>[];
        await for (final part in response.timeout(effectiveTimeout)) {
          bytes.addAll(part);
          if (bytes.length > maxLength) throw ModuleErrors.tooLong;
        }
        return parseJsonObject(bytes);
      },
    );
  }

  static Future<Map<String, dynamic>> parseJsonObject(List<int> bytes) async {
    final Object? decoded;
    try {
      // Hundreds of episodes at once would hold up the app.
      decoded = bytes.length < 50000
          ? _decode(bytes)
          : await Isolate.run(() => _decode(bytes));
    } on FormatException {
      throw ModuleErrors.invalidJson;
    }
    return switch (decoded) {
      final Map<String, dynamic> object => object,
      // Some servers have nothing around their lists.
      final List<dynamic> list => {_self: list},
      _ => throw ModuleErrors.invalidJson,
    };
  }

  static Object? _decode(List<int> bytes) =>
      jsonDecode(utf8.decode(bytes, allowMalformed: true));

  /// Where the video at [rawUrl] is in the end, and which headers may go there.
  /// A player that is sent to another server takes all of them along, so it
  /// isn't left to find out by itself. What is in [signIn] only goes to the
  /// server of [rawUrl].
  Future<({String url, Map<String, String> headers})> locate(
    String rawUrl, {
    Map<String, String> signIn = const {},
    Map<String, String> headers = const {},
    Duration? timeout,
  }) =>
      _ask(
        rawUrl,
        signIn: signIn,
        headers: {
          HttpHeaders.acceptHeader: '*/*',
          ...headers,
          HttpHeaders.rangeHeader: 'bytes=0-0',
        },
        timeout: timeout ?? this.timeout,
        read: (response, uri, signIn) async {
          if (response.statusCode < 200 || response.statusCode >= 300) {
            throw ModuleErrors.httpStatus(response.statusCode);
          }
          return (url: '$uri', headers: {...headers, ...signIn});
        },
      );

  /// Follows the server to where it leads, and hands [read] what is there. Each
  /// new address has to pass the same check as the first.
  Future<T> _ask<T>(
    String rawUrl, {
    Map<String, String> signIn = const {},
    Map<String, String> headers = const {},
    required Duration timeout,
    required Future<T> Function(
      HttpClientResponse response,
      Uri uri,
      Map<String, String> signIn,
    ) read,
  }) async {
    validateUrl(rawUrl, trust: trust);
    var uri = Uri.parse(rawUrl.trim());
    final isAtHome = isHomeNetworkHost(uri.host);
    final client = _createClient()..connectionTimeout = timeout;
    try {
      for (var hop = 0; hop <= _maxRedirects; hop++) {
        validateUrl('$uri', trust: trust);
        final request = await _connect(client, uri, timeout);
        request.followRedirects = false;
        final sent = {...headers, ...signIn};
        sent.forEach((name, value) {
          if (name.isNotEmpty && value.isNotEmpty) {
            request.headers.set(name, value);
          }
        });
        final response = await request.close().timeout(timeout);
        final leadsTo = response.headers.value(HttpHeaders.locationHeader);
        if (!response.isRedirect || leadsTo == null) {
          return await read(response, uri, signIn);
        }
        final next = uri.resolve(leadsTo);
        if (uri.isScheme('https') && !next.isScheme('https')) {
          throw ModuleErrors.insecureRemoteUrl;
        }
        // What is meant for this server is none of another one's business.
        if (next.host != uri.host) signIn = const {};
        uri = next;
      }
      throw ModuleErrors.endlessRedirects;
    } on ModuleException {
      rethrow;
    } on TimeoutException {
      throw ModuleErrors.timedOut;
    } catch (_) {
      throw isAtHome
          ? ModuleErrors.homeNetworkFailure
          : ModuleErrors.networkFailure;
    } finally {
      client.close(force: true);
    }
  }

  /// Nothing has been told to the server yet when this fails.
  Future<HttpClientRequest> _connect(
    HttpClient client,
    Uri uri,
    Duration timeout,
  ) async {
    X509Certificate? refused;
    client.badCertificateCallback = (certificate, host, port) {
      if (trust?.accepts(certificate, host, port) ?? false) return true;
      refused = certificate;
      return false;
    };
    try {
      return await client.getUrl(uri).timeout(timeout);
    } catch (_) {
      if (refused case final certificate?) {
        throw ModuleDoubt(
          trust?.isPlain ?? true
              ? 'The certificate of the server isn\'t trusted.'
              : 'The server has another certificate than before. If that is '
                  'right, sign in again.',
          uri.host,
          ModuleTrust.certificate(ModuleTrust.nameOf(uri.host, uri.port),
              ModuleTrust.printOf(certificate)),
        );
      }
      if (isSigningIn && uri.isScheme('https')) {
        final plain = uri.replace(
            scheme: 'http', port: uri.port == 443 ? 80 : uri.port);
        if (await _isThere(plain)) {
          throw ModuleDoubt(
            '${uri.host} doesn\'t use https.',
            uri.host,
            ModuleTrust.plain(ModuleTrust.nameOf(plain.host, plain.port)),
          );
        }
      }
      rethrow;
    }
  }

  /// Whether a server answers at [uri]. It isn't told anything.
  Future<bool> _isThere(Uri uri) async {
    const patience = Duration(seconds: 5);
    final client = _createClient()..connectionTimeout = patience;
    try {
      final request =
          await client.get(uri.host, uri.port, '/').timeout(patience);
      request.followRedirects = false;
      await request.close().timeout(patience);
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  static Uri buildRequestUri({
    required String baseUrl,
    required ModuleRequestSpec spec,
    required Map<String, String> values,
    ModuleAuthInject? inject,
    ModuleTrust? trust,
  }) {
    final trimmedBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    validateUrl(trimmedBase, trust: trust);

    // Some people write the parameters behind the path.
    final whole = spec.path.trim();
    final mark = whole.indexOf('?');
    var path = mark < 0 ? whole : whole.substring(0, mark);
    if (!path.startsWith('/')) path = '/$path';
    path = fillIn(path, values, encode: encodeInPath);

    final queryParams = <String, String>{};
    final written = {
      if (mark >= 0) ...Uri.splitQueryString(whole.substring(mark + 1)),
      ...spec.query,
    };
    written.forEach((k, v) {
      if (!_isBlank(v, values)) queryParams[k] = fillIn(v, values);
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
      if (!_isBlank(v, values)) out[k] = fillIn(v, values);
    });
    if (inject != null && inject.location == 'header') {
      final secretOrVal = values[inject.fieldKey] ?? '';
      if (secretOrVal.isNotEmpty) {
        out[inject.name] = '${inject.prefix}$secretOrVal';
      }
    }
    return cleanHeaders(out);
  }

  /// What HTTP itself decides, and nobody else.
  static const _reserved = {
    'host',
    'connection',
    'content-length',
    'transfer-encoding',
    'range',
  };

  static Map<String, String> cleanHeaders(Map<String, String> headers) => {
        for (final MapEntry(:key, :value) in headers.entries)
          if (RegExp(r"^[A-Za-z0-9!#$%&'*+.^_`|~-]+$").hasMatch(key) &&
              !_reserved.contains(key.toLowerCase()))
            key: value.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ''),
      };

  static final _placeholder = RegExp(r'\{\{([^}]+)\}\}');

  /// The names between two pairs of braces that [template] has.
  static Iterable<String> namesIn(String template) =>
      _placeholder.allMatches(template).map((match) => _nameOf(match));

  static String _nameOf(Match match) {
    final key = match.group(1)!.trim();
    return key.startsWith('auth.') ? key.substring(5) : key;
  }

  /// Whether [template] has names in it, but nothing to put in their place.
  static bool _isBlank(String template, Map<String, String> values) =>
      namesIn(template).isNotEmpty &&
      namesIn(template).every((name) => (values[name] ?? '').isEmpty);

  /// Puts [values] in the place of the names in [template].
  static String fillIn(
    String template,
    Map<String, String> values, {
    String Function(String value)? encode,
  }) =>
      template.replaceAllMapped(_placeholder, (match) {
        final value = values[_nameOf(match)] ?? '';
        return encode == null ? value : encode(value);
      });

  /// What comes from a server may be a path of several parts.
  static String encodeInPath(String value) =>
      value.split('/').map(Uri.encodeComponent).join('/');

  /// What an answer without a name for its list is kept under.
  static const _self = '@self';

  static dynamic extractPath(dynamic root, String? path) {
    if (path == null || path.isEmpty || path == _self) {
      return root is Map && root[_self] is List ? root[_self] : root;
    }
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
}
