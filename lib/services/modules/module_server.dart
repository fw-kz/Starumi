import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:kazumi/request/config/api_endpoints.dart';
import 'package:kazumi/request/core/network_config.dart';
import 'package:kazumi/services/modules/module_definition.dart';
import 'package:kazumi/services/modules/module_failure.dart';
import 'package:kazumi/services/modules/module_web.dart';

/// Tells the devices at home from the rest of the world.
class ModuleAddresses {
  const ModuleAddresses({this.lookUp = InternetAddress.lookup});

  final Future<List<InternetAddress>> Function(String host) lookUp;

  Future<bool> isAtHome(String host) async {
    final name = host.toLowerCase();
    if (InternetAddress.tryParse(name) case final address?) {
      return isPrivate(address);
    }
    // A name without a dot can only be a device nearby, such as "nas".
    if (!name.contains('.') ||
        const ['.local', '.lan', '.localhost', '.home.arpa']
            .any(name.endsWith)) {
      return true;
    }
    try {
      final found = await lookUp(name).timeout(const Duration(seconds: 5));
      return found.any(isPrivate);
    } catch (_) {
      return false;
    }
  }

  static bool isPrivate(InternetAddress address) {
    if (address.isLoopback || address.isLinkLocal) return true;
    final bytes = address.rawAddress;
    if (address.type == InternetAddressType.IPv4) {
      return switch (bytes) {
        [0, ...] || [10, ...] || [192, 168, ...] => true,
        [172, final second, ...] => second >= 16 && second < 32,
        // What VPNs such as Tailscale give to somebody's own devices.
        [100, final second, ...] => second >= 64 && second < 128,
        _ => false,
      };
    }
    // An IPv4 address in the clothes of IPv6.
    if (bytes.take(10).every((byte) => byte == 0) &&
        bytes[10] == 0xff &&
        bytes[11] == 0xff) {
      return isPrivate(InternetAddress.fromRawAddress(bytes.sublist(12)));
    }
    return bytes[0] & 0xfe == 0xfc;
  }
}

/// Fetches the files of modules, and what their scripts ask for. No address is
/// ever logged, since it may have a token in it.
class ModuleServer {
  const ModuleServer({
    this.addresses = const ModuleAddresses(),
    this.timeout = const Duration(seconds: 15),
    this.maxBytes = 10 * 1024 * 1024,
    this.createClient = _createClient,
    this.usesProxy = _usesProxy,
  });

  final ModuleAddresses addresses;

  /// How long a site has to begin its answer, and between its parts.
  final Duration timeout;
  final int maxBytes;
  final HttpClient Function() createClient;

  /// Whether somebody else asks the sites for the app.
  final bool Function() usesProxy;

  static bool _usesProxy() => NetworkConfig.fromSettings().hasProxy;

  /// The certificate of a proxy would do in the rest of the app. A script that
  /// somebody else has put in the place of the right one would run.
  static HttpClient _createClient() => NetworkConfig.fromSettings()
      .copyWith(allowBadCertificates: false)
      .createHttpClient();

  /// The web for the script of [module].
  Future<ModuleSite> siteOf(ModuleDefinition module) async => ModuleSite(this,
      isAtHome: switch (module.site) {
        null => false,
        final site => await addresses.isAtHome(site.host),
      });

  /// Returns a file of a module. A script is only taken from where nobody can
  /// change it on the way.
  Future<Uint8List> fetch(Uri address) async {
    final web = ModuleSite(this, isAtHome: true, isFile: true);
    try {
      final answer = await web.ask(ModuleRequest(address));
      return switch (answer.status) {
        >= 200 && < 300 => answer.bytes,
        404 || 410 => throw const ModuleFailure(
            'There is nothing at this address', isMissing: true),
        final code =>
          throw ModuleFailure('${address.host} refused to answer ($code)'),
      };
    } finally {
      web.close();
    }
  }
}

/// The web as one module sees it, with cookies of its own.
class ModuleSite {
  /// Only a module whose own site is at home gets to anything else there. No
  /// other one has a reason to ask somebody's router.
  ModuleSite(this._server, {required this.isAtHome, this.isFile = false});

  final ModuleServer _server;
  final bool isAtHome;

  /// Whether it is the module itself that is fetched.
  final bool isFile;

  HttpClient? _client;
  bool _isClosed = false;
  final _cookies = CookieJar();
  final _known = <String, Future<bool>>{};

  static const _maxRedirects = 10;
  static const _leadsOn = {301, 302, 303, 307, 308};

  /// Sites hand out other pages, or none, to what isn't a browser. This is how
  /// an app that shows web pages calls itself.
  static const userAgent = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac '
      'OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 '
      'Starumi/${ApiEndpoints.version}';

  /// What HTTP itself decides, and nobody else. A site that is told of other
  /// ways to compress would use them, and only gzip can be read here.
  static const _reserved = {
    'host',
    'connection',
    'content-length',
    'transfer-encoding',
    'accept-encoding',
  };

  /// What was meant for one site only.
  static const _personal = {'authorization', 'cookie'};

  void close() {
    _isClosed = true;
    _client?.close(force: true);
  }

  /// Returns what comes back, whatever its status is. Without [reads] that is
  /// only the beginning of it, as a video can be very long.
  Future<ModuleAnswer> ask(ModuleRequest request, {bool reads = true}) async {
    try {
      return await _ask(request, reads: reads);
    } on TimeoutException {
      throw ModuleFailure('${request.address.host} takes too long to answer');
    } on TlsException {
      throw ModuleFailure('${request.address.host} has a certificate that '
          'can\'t be trusted');
    } on SocketException {
      throw ModuleFailure('${request.address.host} doesn\'t answer. Check that '
          'you are connected');
    } on HttpException {
      throw ModuleFailure(
          'The connection to ${request.address.host} was lost');
    }
  }

  Future<ModuleAnswer> _ask(ModuleRequest asked, {required bool reads}) async {
    var address = asked.address;
    var method = asked.method;
    var headers = asked.headers;
    var body = const {'GET', 'HEAD'}.contains(method) ? null : asked.body;
    for (var hop = 0; hop <= _maxRedirects; hop++) {
      await _check(address);
      if (_isClosed) throw const ModuleFailure('The module has stopped');
      final client = _client ??= _server.createClient()
        ..connectionTimeout = _server.timeout
        ..maxConnectionsPerHost = 6
        ..userAgent = userAgent;
      final request =
          await client.openUrl(method, address).timeout(_server.timeout);
      // A name can lead elsewhere the second time that it is looked up. Nothing
      // has been sent so far.
      final to = request.connectionInfo?.remoteAddress.address;
      if (!isAtHome &&
          to != null &&
          await _server.addresses.isAtHome(to) &&
          !_server.usesProxy()) {
        request.abort();
        throw _atHome(address);
      }
      // Each new address has to pass the same check.
      request.followRedirects = false;
      await _write(request, address, headers, body, isJson: asked.isJson);
      final response = await request.close().timeout(_server.timeout);
      await _keep(address, response);

      final leadsTo = response.headers.value(HttpHeaders.locationHeader);
      if (!asked.follows ||
          leadsTo == null ||
          !_leadsOn.contains(response.statusCode)) {
        return ModuleAnswer(
          status: response.statusCode,
          address: address,
          headers: _headersOf(response),
          bytes: reads ? await _receive(response) : await _leave(response),
        );
      }
      final next = address.resolve(leadsTo);
      if (next.origin != address.origin) {
        headers = {
          for (final MapEntry(:key, :value) in headers.entries)
            if (!_personal.contains(key.toLowerCase())) key: value,
        };
      }
      // Browsers only send something once, except after the last two.
      if (switch (response.statusCode) {
        303 => method != 'HEAD',
        301 || 302 => method == 'POST',
        _ => false,
      }) {
        method = 'GET';
        body = null;
      }
      // Leaves the connection ready for the next one.
      unawaited(response.drain<void>().catchError((_) {}));
      address = next;
    }
    throw ModuleFailure('${asked.address.host} leads round in circles');
  }

  Future<void> _write(
    HttpClientRequest request,
    Uri address,
    Map<String, String> headers,
    String? body, {
    required bool isJson,
  }) async {
    request.headers
      ..set(HttpHeaders.acceptHeader, '*/*')
      ..set(HttpHeaders.acceptLanguageHeader, 'en-GB,en;q=0.9');
    final cookies = [
      for (final cookie in await _cookies.loadForRequest(address))
        '${cookie.name}=${cookie.value}',
    ];
    var hasType = false;
    for (final MapEntry(:key, :value) in headers.entries) {
      final name = key.toLowerCase();
      if (_reserved.contains(name)) continue;
      if (name == 'cookie') {
        cookies.add(value);
        continue;
      }
      hasType |= name == 'content-type';
      try {
        request.headers
            .set(key, value.trim(), preserveHeaderCase: true);
      } on FormatException {
        // It has signs in it that no site could read either.
      }
    }
    if (cookies.isNotEmpty) {
      request.headers.set(HttpHeaders.cookieHeader, cookies.join('; '));
    }
    if (body == null) return;
    if (!hasType) {
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        isJson ? 'application/json' : 'application/x-www-form-urlencoded',
      );
    }
    final bytes = utf8.encode(body);
    request
      ..contentLength = bytes.length
      ..add(bytes);
  }

  Future<void> _keep(Uri address, HttpClientResponse response) async {
    try {
      await _cookies.saveFromResponse(address, response.cookies);
    } on Exception {
      // One that breaks the rules isn't kept.
    }
  }

  Future<void> _check(Uri address) async {
    if (address.host.isEmpty ||
        !const {'http', 'https'}.contains(address.scheme)) {
      throw const ModuleFailure('The address has to start with https://');
    }
    final isNear = await (_known[address.host] ??=
        _server.addresses.isAtHome(address.host));
    if (isNear && !isAtHome) throw _atHome(address);
    if (isFile && !isNear && address.scheme != 'https') {
      throw ModuleFailure('Use https:// for ${address.host}. Others on the way '
          'could change the module otherwise');
    }
  }

  static ModuleFailure _atHome(Uri address) =>
      ModuleFailure('A module can\'t ask ${address.host}, which is in your '
          'home network');

  static Map<String, String> _headersOf(HttpClientResponse response) {
    final all = <String, String>{};
    response.headers.forEach((name, values) {
      // As they are usually written, and as iOS hands them out.
      final usual = name
          .split('-')
          .map((part) => part.isEmpty
              ? part
              : '${part[0].toUpperCase()}${part.substring(1)}')
          .join('-');
      all[usual] = values.join(', ');
    });
    return all;
  }

  static Future<Uint8List> _leave(HttpClientResponse response) async {
    await response.listen(null, onError: (_) {}).cancel();
    return Uint8List(0);
  }

  Future<Uint8List> _receive(HttpClientResponse response) async {
    final bytes = BytesBuilder(copy: false);
    await for (final part in response.timeout(_server.timeout)) {
      bytes.add(part);
      if (bytes.length > _server.maxBytes) {
        throw const ModuleFailure('The answer is too long');
      }
    }
    return bytes.takeBytes();
  }
}
