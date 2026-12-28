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
import 'package:kazumi/services/modules/phone_web.dart';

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
    this.timeout = const Duration(seconds: 25),
    this.maxBytes = 10 * 1024 * 1024,
    this.createClient = _createClient,
    this.usesProxy = _usesProxy,
    this.phone = _phone,
  });

  final ModuleAddresses addresses;

  /// How long a site has to begin its answer, and between its parts.
  final Duration timeout;
  final int maxBytes;
  final HttpClient Function() createClient;

  /// Whether somebody else asks the sites for the app.
  final bool Function() usesProxy;

  /// The network of the phone, or null where there is none to use.
  final PhoneWeb? Function() phone;

  static PhoneWeb? _phone() => Platform.isIOS ? const PhoneWeb() : null;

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

typedef _Said = ({
  int status,
  Map<String, String> headers,
  Uint8List body,
  String? leadsTo,
});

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

  /// What went wrong last, for whoever only hears that nothing was found.
  String? trouble;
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
      final answer = await _ask(request, reads: reads);
      if (answer.status >= 400) {
        final host = answer.address.host;
        // This is how the largest of those who guard sites says it.
        trouble = answer.headers['Cf-Mitigated'] == 'challenge'
            ? '$host only answers after a check that a person is there, which '
                'a module can\'t pass'
            : '$host refused to answer (${answer.status})';
      }
      return answer;
    } on Exception catch (e) {
      final host = request.address.host;
      final failure = switch (e) {
        ModuleFailure() => e,
        TimeoutException() => ModuleFailure('$host takes too long to answer'),
        TlsException() =>
          ModuleFailure('$host has a certificate that can\'t be trusted'),
        SocketException() => ModuleFailure(
            '$host doesn\'t answer. Check that you are connected'),
        HttpException() => ModuleFailure('The connection to $host was lost'),
        _ => null,
      };
      if (failure == null) rethrow;
      trouble = failure.message;
      throw failure;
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
      final sent = await _headersFor(address, headers, body,
          isJson: asked.isJson);
      final bytes = body == null ? null : utf8.encode(body);
      final phone = switch (_server.phone()) {
        final phone? when !_server.usesProxy() => phone,
        _ => null,
      };
      final (:status, headers: said, body: received, :leadsTo) =
          phone == null
              ? await _byItself(address, method, sent, bytes,
                  reads: reads, follows: asked.follows)
              : await _byPhone(phone, address, method, sent, bytes,
                  reads: reads);
      if (!asked.follows || leadsTo == null || !_leadsOn.contains(status)) {
        return ModuleAnswer(
          status: status,
          address: address,
          headers: said,
          bytes: received,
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
      if (switch (status) {
        303 => method != 'HEAD',
        301 || 302 => method == 'POST',
        _ => false,
      }) {
        method = 'GET';
        body = null;
      }
      address = next;
    }
    throw ModuleFailure('${asked.address.host} leads round in circles');
  }

  Future<_Said> _byPhone(PhoneWeb phone, Uri address, String method,
      Map<String, String> headers, Uint8List? body,
      {required bool reads}) async {
    final answer = await phone.ask(
      address,
      method: method,
      headers: headers,
      body: body,
      reads: reads,
      most: _server.maxBytes,
      timeout: _server.timeout,
    );
    // A name can lead elsewhere the second time that it is looked up.
    if (answer.from case final from?
        when !isAtHome && await _server.addresses.isAtHome(from.address)) {
      throw _atHome(address);
    }
    await _keep(address, answer.cookies);
    String? leadsTo;
    for (final MapEntry(:key, :value) in answer.headers.entries) {
      if (key.toLowerCase() == HttpHeaders.locationHeader) leadsTo = value;
    }
    return (
      status: answer.status,
      headers: {
        for (final MapEntry(:key, :value) in answer.headers.entries)
          _usualName(key): value,
      },
      body: answer.body,
      leadsTo: leadsTo,
    );
  }

  /// Without the phone: in tests, and through a proxy.
  Future<_Said> _byItself(Uri address, String method,
      Map<String, String> headers, Uint8List? body,
      {required bool reads, required bool follows}) async {
    final client = _client ??= _server.createClient()
      ..connectionTimeout = _server.timeout
      ..maxConnectionsPerHost = 6
      ..userAgent = userAgent;
    final request =
        await client.openUrl(method, address).timeout(_server.timeout);
    // A name can lead elsewhere the second time that it is looked up. Nothing
    // has been sent so far.
    final to = request.connectionInfo?.remoteAddress;
    if (!isAtHome &&
        to != null &&
        await _server.addresses.isAtHome(to.address) &&
        !_server.usesProxy()) {
      request.abort();
      throw _atHome(address);
    }
    // Each new address has to pass the same check.
    request.followRedirects = false;
    headers.forEach((name, value) =>
        request.headers.set(name, value, preserveHeaderCase: true));
    if (body != null) {
      request
        ..contentLength = body.length
        ..add(body);
    }
    final response = await request.close().timeout(_server.timeout);
    try {
      await _keep(address, response.cookies);
    } on Exception {
      // One that breaks the rules isn't kept.
    }
    final leadsTo = response.headers.value(HttpHeaders.locationHeader);
    final Uint8List received;
    if (follows && leadsTo != null && _leadsOn.contains(response.statusCode)) {
      // Leaves the connection ready for the next one.
      unawaited(response.drain<void>().catchError((_) {}));
      received = Uint8List(0);
    } else {
      received = reads ? await _receive(response) : await _leave(response);
    }
    return (
      status: response.statusCode,
      headers: _headersOf(response),
      body: received,
      leadsTo: leadsTo,
    );
  }

  /// What is sent along, with the cookies of the module.
  Future<Map<String, String>> _headersFor(
    Uri address,
    Map<String, String> headers,
    String? body, {
    required bool isJson,
  }) async {
    // By the small letters of their names, so that none is there twice.
    final sent = <String, (String, String)>{
      'accept': ('Accept', '*/*'),
      'accept-language': ('Accept-Language', 'en-GB,en;q=0.9'),
      'user-agent': ('User-Agent', userAgent),
      if (body != null)
        'content-type': (
          'Content-Type',
          isJson ? 'application/json' : 'application/x-www-form-urlencoded',
        ),
    };
    final cookies = [
      for (final cookie in await _cookies.loadForRequest(address))
        '${cookie.name}=${cookie.value}',
    ];
    for (final MapEntry(:key, :value) in headers.entries) {
      final name = key.toLowerCase();
      if (_reserved.contains(name)) continue;
      if (name == 'cookie') {
        cookies.add(value);
      } else if (_name.hasMatch(key) && !_unreadable.hasMatch(value.trim())) {
        sent[name] = (key, value.trim());
      }
    }
    if (cookies.isNotEmpty) sent['cookie'] = ('Cookie', cookies.join('; '));
    return {for (final (name, value) in sent.values) name: value};
  }

  static final _name = RegExp(r"^[!#$%&'*+.^_`|~0-9A-Za-z-]+$");

  /// What HTTP has no way to send.
  static final _unreadable = RegExp(r'[^\t\x20-\x7e\x80-\xff]');

  Future<void> _keep(Uri address, List<Cookie> cookies) async {
    try {
      await _cookies.saveFromResponse(address, cookies);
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

  /// As they are usually written, and as iOS hands most of them out.
  static String _usualName(String name) => name
      .split('-')
      .map((part) => part.isEmpty
          ? part
          : '${part[0].toUpperCase()}${part.substring(1).toLowerCase()}')
      .join('-');

  static Map<String, String> _headersOf(HttpClientResponse response) {
    final all = <String, String>{};
    response.headers.forEach(
        (name, values) => all[_usualName(name)] = values.join(', '));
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
