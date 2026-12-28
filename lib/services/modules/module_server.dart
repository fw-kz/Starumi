import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:kazumi/request/config/api_endpoints.dart';
import 'package:kazumi/request/core/network_config.dart';

/// Why a module couldn't do what it was asked for, in words for the person.
class ModuleFailure implements Exception {
  const ModuleFailure(
    this.message, {
    this.needsSignIn = false,
    this.isMissing = false,
    this.isRefusal = false,
  });

  final String message;

  /// Whether signing in again is what helps.
  final bool needsSignIn;

  /// Whether the server answered, but doesn't have it.
  final bool isMissing;

  /// Whether the server has it, but not for everybody.
  final bool isRefusal;

  @override
  String toString() => message;
}

/// A server that people let the app talk to, though it can't do that safely.
/// It goes for this one server only, and is kept with the account there.
class ModuleTrust {
  /// Without encryption.
  const ModuleTrust.plain(this.server) : certificate = null;

  /// With a certificate that nobody vouches for, known by its SHA-256.
  const ModuleTrust.certificate(this.server, String this.certificate);

  /// Null when nothing was decided for the server of [account].
  static ModuleTrust? of(Map<String, String> account) =>
      switch (account[_key]?.split(' ')) {
        [final server] => ModuleTrust.plain(server),
        [final server, final certificate] =>
          ModuleTrust.certificate(server, certificate),
        _ => null,
      };

  /// No module can ask for this, since what it names begins with a letter.
  static const _key = '*trust';

  static String nameOf(String host, int port) => '$host:$port';
  static String printOf(X509Certificate certificate) =>
      '${sha256.convert(certificate.der)}';

  /// Its name and port.
  final String server;
  final String? certificate;

  bool get isPlain => certificate == null;

  /// What an account keeps of it.
  Map<String, String> get entry => {
        _key: [server, ?certificate].join(' '),
      };

  bool goesFor(Uri address) =>
      address.isScheme(isPlain ? 'http' : 'https') &&
      server == nameOf(address.host, address.port);

  bool allows(Uri address) => isPlain && goesFor(address);

  bool accepts(X509Certificate certificate, String host, int port) =>
      !isPlain &&
      server == nameOf(host, port) &&
      this.certificate == printOf(certificate);
}

/// The server can't be talked to safely. Whoever owns it may go on all the same
/// with [trust].
class ModuleDoubt extends ModuleFailure {
  const ModuleDoubt(super.message, this.host, this.trust);

  final String host;
  final ModuleTrust trust;
}

/// Decides which addresses may be asked.
///
/// What is entered to sign in must not travel through the internet for others
/// to read. Without encryption it therefore only goes to somebody's own home,
/// where few servers have a certificate, or where people have said that it may.
class ModuleAddresses {
  const ModuleAddresses({this.lookUp = InternetAddress.lookup});

  final Future<List<InternetAddress>> Function(String host) lookUp;

  /// Reads the address of a server as people type it, or copy it from their
  /// browser. What comes from [until] on is left out. Away from home it gets
  /// https:// even when somebody typed http://, unless [trust] allows that.
  Future<Uri?> read(String text,
      {String until = '', ModuleTrust? trust}) async {
    var typed = text.trim();
    if (typed.isEmpty || typed.contains(RegExp(r'\s'))) return null;
    final named = typed.contains('://');
    if (!named) typed = 'http://$typed';
    final address = Uri.tryParse(typed);
    if (address == null ||
        address.host.isEmpty ||
        !const {'http', 'https'}.contains(address.scheme)) {
      return null;
    }
    var path = address.path;
    final end = until.isEmpty ? -1 : path.indexOf(until);
    if (end >= 0) path = path.substring(0, end);
    path = path.replaceFirst(RegExp(r'/+$'), '');
    final read = Uri(
      scheme: 'http',
      host: address.host,
      port: address.hasPort ? address.port : null,
      path: path,
    );
    final plain = (trust?.allows(read) ?? false) ||
        !(named && address.isScheme('https')) && await isAtHome(address.host);
    return plain ? read : read.replace(scheme: 'https');
  }

  Future<void> check(Uri address) async {
    if (address.host.isEmpty ||
        !const {'http', 'https'}.contains(address.scheme)) {
      throw const ModuleFailure('The address has to start with https://');
    }
    if (address.scheme == 'https' || await isAtHome(address.host)) return;
    throw ModuleFailure('Use https:// for ${address.host}. An address without '
        'encryption only works in your home network');
  }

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
      final found =
          await lookUp(name).timeout(const Duration(seconds: 5));
      return found.isNotEmpty && found.every(isPrivate);
    } catch (_) {
      return false;
    }
  }

  static bool isPrivate(InternetAddress address) {
    if (address.isLoopback || address.isLinkLocal) return true;
    final bytes = address.rawAddress;
    if (address.type == InternetAddressType.IPv4) {
      return switch (bytes) {
        [10, ...] || [192, 168, ...] => true,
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

/// Asks the server of a module. No address is ever logged, since it may have
/// a token in it.
class ModuleServer {
  const ModuleServer({
    this.addresses = const ModuleAddresses(),
    this.timeout = const Duration(seconds: 12),
    this.maxBytes = 8 * 1024 * 1024,
    this.createClient = _createClient,
    this.trust,
    this.isSigningIn = false,
  });

  final ModuleAddresses addresses;

  /// How long a server has for each answer.
  final Duration timeout;
  final int maxBytes;
  final HttpClient Function() createClient;

  /// What people have decided about the server, if they had to.
  final ModuleTrust? trust;

  /// Whether somebody is there to decide it now.
  final bool isSigningIn;

  /// The same for the server of [account], which may need more time.
  ModuleServer of(Map<String, String> account,
      {Duration? timeout, bool isSigningIn = false}) {
    final trust = ModuleTrust.of(account);
    if (trust == null && timeout == null && !isSigningIn) return this;
    return ModuleServer(
      addresses: addresses,
      timeout: timeout ?? this.timeout,
      maxBytes: maxBytes,
      createClient: createClient,
      trust: trust,
      isSigningIn: isSigningIn,
    );
  }

  /// See [ModuleAddresses.check].
  Future<void> check(Uri address) async {
    if (trust?.allows(address) ?? false) return;
    await addresses.check(address);
  }

  static const _maxRedirects = 5;
  static const _leadsOn = {301, 302, 303, 307, 308};

  /// The proxy's own certificate would do in the rest of the app. What people
  /// sign in with only goes where the certificate is right.
  static HttpClient _createClient() => NetworkConfig.fromSettings()
      .copyWith(allowBadCertificates: false)
      .createHttpClient();

  /// Returns the JSON that comes back.
  Future<Object?> ask(
    Uri address, {
    String method = 'GET',
    Map<String, String> headers = const {},
    Object? body,
    Map<String, String>? form,
  }) async {
    final bytes = await fetch(address,
        method: method, headers: headers, body: body, form: form);
    try {
      return await readJson(bytes);
    } on FormatException {
      throw const ModuleFailure('The server gave an answer that can\'t be '
          'read. Its address may be wrong');
    }
  }

  /// Hundreds of episodes at once would hold up the app.
  static Future<Object?> readJson(List<int> bytes) async {
    Object? read() => jsonDecode(utf8.decode(bytes, allowMalformed: true));
    return bytes.length < 50000 ? read() : Isolate.run(read);
  }

  Future<List<int>> fetch(
    Uri address, {
    String method = 'GET',
    Map<String, String> headers = const {},
    Object? body,
    Map<String, String>? form,
  }) =>
      _talk(
        address,
        (client) => _send(
          client,
          address,
          method: method,
          headers: headers,
          general: const {HttpHeaders.acceptHeader: 'application/json'},
          type: body != null
              ? ContentType.json
              : form != null
                  ? ContentType('application', 'x-www-form-urlencoded',
                      charset: 'utf-8')
                  : null,
          content: body != null
              ? utf8.encode(jsonEncode(body))
              : form != null
                  ? utf8.encode(Uri(queryParameters: form).query)
                  : null,
          read: (response, _, _) => _receive(response),
        ),
      );

  /// Where the video at [address] is in the end, and which of [headers] may go
  /// there. A player that is sent to another server takes all of them along, so
  /// it isn't left to find out by itself.
  Future<({Uri address, Map<String, String> headers})> locate(
    Uri address, {
    Map<String, String> headers = const {},
  }) =>
      _talk(
        address,
        (client) => _send(
          client,
          address,
          headers: headers,
          general: const {
            HttpHeaders.acceptHeader: '*/*',
            HttpHeaders.rangeHeader: 'bytes=0-0',
          },
          // The disk with the video may have to wake up first.
          timeout: timeout * 3,
          read: (response, address, headers) async {
            if (_problemOf(response.statusCode) case final problem?) {
              throw problem;
            }
            return (address: address, headers: headers);
          },
        ),
      );

  Future<T> _talk<T>(
      Uri address, Future<T> Function(HttpClient client) ask) async {
    final client = createClient()
      ..connectionTimeout = timeout
      ..userAgent = 'Starumi/${ApiEndpoints.version}';
    try {
      return await ask(client);
    } on TimeoutException {
      throw const ModuleFailure('The server takes too long to answer. '
          'Try again');
    } on TlsException {
      throw const ModuleFailure('The server and Starumi couldn\'t agree on how '
          'to encrypt the connection');
    } on SocketException {
      throw ModuleFailure('The server doesn\'t answer. Check that it is on '
          'and that you are connected${await _atHomeNote(address)}');
    } on HttpException {
      throw const ModuleFailure('The connection to the server was lost. '
          'Try again');
    } finally {
      client.close(force: true);
    }
  }

  /// Nothing has been told to the server yet when this fails.
  Future<HttpClientRequest> _connect(
      HttpClient client, String method, Uri address, Duration timeout) async {
    X509Certificate? refused;
    client.badCertificateCallback = (certificate, host, port) {
      if (trust?.accepts(certificate, host, port) ?? false) return true;
      refused = certificate;
      return false;
    };
    try {
      return await client.openUrl(method, address).timeout(timeout);
    } catch (_) {
      if (refused case final certificate?) {
        throw ModuleDoubt(
          trust?.isPlain ?? true
              ? 'The certificate of the server isn\'t trusted'
              : 'The server has another certificate than before. If that is '
                  'right, sign in again',
          address.host,
          ModuleTrust.certificate(
              ModuleTrust.nameOf(address.host, address.port),
              ModuleTrust.printOf(certificate)),
        );
      }
      if (isSigningIn && address.isScheme('https')) {
        final plain = address.replace(
            scheme: 'http', port: address.port == 443 ? 80 : address.port);
        if (await _isThere(plain)) {
          throw ModuleDoubt(
            '${address.host} doesn\'t use https',
            address.host,
            ModuleTrust.plain(ModuleTrust.nameOf(plain.host, plain.port)),
          );
        }
      }
      rethrow;
    }
  }

  /// Whether a server answers at [address]. It isn't told anything.
  Future<bool> _isThere(Uri address) async {
    const patience = Duration(seconds: 5);
    final client = createClient()..connectionTimeout = patience;
    try {
      final request = await client
          .get(address.host, address.port, '/')
          .timeout(patience);
      request.followRedirects = false;
      await request.close().timeout(patience);
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// iOS asks once whether an app may use the local network, and says nothing
  /// from then on.
  Future<String> _atHomeNote(Uri address) async =>
      await addresses.isAtHome(address.host)
          ? ', and that Starumi may use your local network in the Settings '
              'of your iPhone'
          : '';

  /// Follows the server to where it leads, and hands [read] what is there. The
  /// [general] headers may go to anybody.
  Future<T> _send<T>(
    HttpClient client,
    Uri address, {
    String method = 'GET',
    required Map<String, String> headers,
    required Map<String, String> general,
    ContentType? type,
    List<int>? content,
    Duration? timeout,
    required Future<T> Function(HttpClientResponse response, Uri address,
            Map<String, String> headers)
        read,
  }) async {
    timeout ??= this.timeout;
    for (var hop = 0; hop <= _maxRedirects; hop++) {
      await check(address);
      final request = await _connect(client, method, address, timeout);
      // Each new address has to pass the same check.
      request.followRedirects = false;
      general.forEach(request.headers.set);
      headers.forEach(request.headers.set);
      if (content != null) {
        request.headers.contentType = type;
        request.contentLength = content.length;
        request.add(content);
      }
      final response = await request.close().timeout(timeout);
      final leadsTo = response.headers.value(HttpHeaders.locationHeader);
      if (!_leadsOn.contains(response.statusCode) || leadsTo == null) {
        return read(response, address, headers);
      }

      final next = address.resolve(leadsTo);
      if (address.scheme == 'https' && next.scheme == 'http') {
        throw const ModuleFailure('The server wants to go on without '
            'encryption. Its address may be wrong');
      }
      if (next.host != address.host) {
        // What is meant for this server is none of another one's business.
        if (content != null) {
          throw ModuleFailure('The server has moved to ${next.host}. Use that '
              'address');
        }
        headers = const {};
      }
      if (response.statusCode == HttpStatus.seeOther) {
        method = 'GET';
        content = null;
      }
      address = next;
    }
    throw const ModuleFailure('The server sends the app round in circles');
  }

  static ModuleFailure? _problemOf(int statusCode) => switch (statusCode) {
        >= 200 && < 300 => null,
        401 => const ModuleFailure('The server has signed you out',
            needsSignIn: true, isRefusal: true),
        403 => const ModuleFailure('This account isn\'t allowed to do that',
            isRefusal: true),
        404 || 410 => const ModuleFailure(
            'The server doesn\'t have what the module asks for. Its address '
            'may be wrong',
            isMissing: true),
        429 => const ModuleFailure('The server has too much to do. Try again '
            'in a minute'),
        >= 500 => ModuleFailure('The server has a problem of its own '
            '($statusCode). Try again later'),
        final code => ModuleFailure('The server refused to answer ($code)'),
      };

  Future<List<int>> _receive(HttpClientResponse response) async {
    if (_problemOf(response.statusCode) case final problem?) throw problem;
    final bytes = <int>[];
    await for (final part in response.timeout(timeout)) {
      bytes.addAll(part);
      if (bytes.length > maxBytes) {
        throw const ModuleFailure('The answer of the server is too long');
      }
    }
    return bytes;
  }
}
