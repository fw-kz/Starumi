import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/modules/module_failure.dart';
import 'package:kazumi/services/modules/module_server.dart';
import 'package:kazumi/services/modules/module_web.dart';
import 'package:kazumi/services/modules/phone_web.dart';

import 'support/own_certificates.dart';

/// Takes this computer for a site somewhere in the internet, apart from the
/// name "localhost".
class _Away extends ModuleAddresses {
  const _Away();

  @override
  Future<bool> isAtHome(String host) async => host == 'localhost';
}

void main() {
  late HttpServer site;
  late String address;

  /// What was asked for.
  late List<({String method, Uri uri, HttpHeaders headers, String body})> asked;

  /// What each path answers. The others don't exist.
  late Map<String, void Function(HttpResponse response)> pages;

  setUp(() async {
    asked = [];
    pages = {'/': (response) => response.write('fine')};
    site = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    address = 'http://127.0.0.1:${site.port}';
    site.listen((request) async {
      asked.add((
        method: request.method,
        uri: request.uri,
        headers: request.headers,
        body: await utf8.decodeStream(request),
      ));
      final page = pages[request.uri.path];
      if (page == null) request.response.statusCode = 404;
      page?.call(request.response);
      await request.response.close();
    });
  });
  tearDown(() => site.close(force: true));

  ModuleSite web({
    bool isAtHome = false,
    bool isFile = false,
    ModuleAddresses addresses = const _Away(),
    Duration timeout = const Duration(seconds: 5),
    int maxBytes = 1000,
  }) {
    final web = ModuleSite(
      ModuleServer(
        addresses: addresses,
        createClient: HttpClient.new,
        timeout: timeout,
        maxBytes: maxBytes,
      ),
      isAtHome: isAtHome,
      isFile: isFile,
    );
    addTearDown(web.close);
    return web;
  }

  ModuleRequest at(String path) => ModuleRequest(Uri.parse('$address$path'));

  void Function(HttpResponse response) leadTo(String where,
          {int status = 302}) =>
      (response) => response
        ..statusCode = status
        ..headers.set('location', where);

  Matcher fails(Object message) => throwsA(isA<ModuleFailure>()
      .having((failure) => failure.message, 'message', message));

  test('answers with everything, whatever the status is', () async {
    pages['/a'] = (response) => response
      ..statusCode = 503
      ..headers.set('x-more-of-it', 'b')
      ..write('busy');
    final answer = await web().ask(at('/a'));
    expect((answer.status, answer.text()), (503, 'busy'));
    expect(answer.headers['X-More-Of-It'], 'b');
    expect('${answer.address}', '$address/a');
    expect((await web().ask(at('/nothing'))).status, 404);
  });

  test('asks like a browser, unless the script knows better', () async {
    final browser = web();
    await browser.ask(at('/'));
    var headers = asked.single.headers;
    expect(headers.value('user-agent'), ModuleSite.userAgent);
    expect(headers.value('accept'), '*/*');
    expect(headers.value('accept-language'), startsWith('en-GB'));

    await browser.ask(ModuleRequest(Uri.parse('$address/'), headers: {
      'user-agent': 'Mine',
      'Referer': 'https://site.example/',
      // These belong to the connection.
      'Host': 'other.example',
      'Content-Length': '5',
      'Accept-Encoding': 'br',
      // Nobody could read this one.
      'Bad': 'a\nb',
    }));
    headers = asked.last.headers;
    expect(headers['user-agent'], ['Mine']);
    expect(headers.value('referer'), 'https://site.example/');
    expect(headers.value('host'), '127.0.0.1:${site.port}');
    expect(headers.value('content-length'), isNot('5'));
    expect(headers.value('accept-encoding'), 'gzip');
    expect(headers.value('bad'), isNull);
  });

  test('sends what a script wants to send', () async {
    final browser = web();
    Future<(String, String?)> send(String body,
        {String method = 'POST',
        bool isJson = false,
        Map<String, String> headers = const {}}) async {
      await browser.ask(ModuleRequest(Uri.parse('$address/'),
          method: method, body: body, isJson: isJson, headers: headers));
      return (asked.last.body, asked.last.headers.value('content-type'));
    }

    expect(await send('a=ü'), ('a=ü', 'application/x-www-form-urlencoded'));
    expect(await send('{}', isJson: true), ('{}', 'application/json'));
    expect(await send('x', headers: {'Content-Type': 'text/plain'}),
        ('x', 'text/plain'));
    // Nobody reads the body of these.
    expect(await send('x', method: 'GET'), ('', null));
  });

  test('keeps cookies, for each module on its own', () async {
    pages['/in'] =
        (response) => response.cookies.add(Cookie('session', '1')..path = '/');
    final one = web(), other = web();
    await one.ask(at('/in'));
    await one.ask(at('/'));
    expect(asked.last.headers.value('cookie'), 'session=1');
    // Those of the script come on top.
    await one.ask(
        ModuleRequest(Uri.parse('$address/'), headers: {'cookie': 'a=b'}));
    expect(asked.last.headers.value('cookie'), 'session=1; a=b');
    await other.ask(at('/'));
    expect(asked.last.headers.value('cookie'), isNull);
  });

  group('a site that leads on', () {
    test('is followed, in the way browsers do it', () async {
      pages['/old'] = leadTo('/');
      pages['/kept'] = leadTo('/', status: 307);
      final browser = web();
      final answer = await browser.ask(at('/old'));
      expect((answer.text(), '${answer.address}'), ('fine', '$address/'));

      Future<(String, String)> send(String path,
          {String method = 'POST', String? body = 'x'}) async {
        await browser.ask(ModuleRequest(Uri.parse('$address$path'),
            method: method, body: body));
        return (asked.last.method, asked.last.body);
      }

      expect(await send('/old'), ('GET', ''));
      expect(await send('/old', body: null), ('GET', ''));
      expect(await send('/old', method: 'HEAD', body: null), ('HEAD', ''));
      expect(await send('/kept'), ('POST', 'x'));
    });

    test('isn\'t followed when the script wants to see where', () async {
      pages['/old'] = leadTo('/new?a=b');
      final answer = await web()
          .ask(ModuleRequest(Uri.parse('$address/old'), follows: false));
      expect((answer.status, answer.headers['Location']), (302, '/new?a=b'));
      expect(asked, hasLength(1));
    });

    test('elsewhere doesn\'t take personal things along', () async {
      // Another port is another site.
      final other = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => other.close(force: true));
      final headers = <HttpHeaders>[];
      other.listen((request) {
        headers.add(request.headers);
        request.response.close();
      });
      pages['/old'] = leadTo('http://127.0.0.1:${other.port}/');
      await web().ask(ModuleRequest(Uri.parse('$address/old'), headers: {
        'Authorization': 'secret',
        'Cookie': 'a=b',
        'Referer': 'https://site.example/',
      }));
      expect(headers.single.value('authorization'), isNull);
      expect(headers.single.value('cookie'), isNull);
      expect(headers.single.value('referer'), 'https://site.example/');
    });

    test('in circles is left alone', () async {
      pages['/round'] = leadTo('/round');
      await expectLater(web().ask(at('/round')), fails(contains('circles')));
      expect(asked.length, lessThan(15));
    });
  });

  test('looks at a video without fetching it', () async {
    pages['/video'] = (response) => response.add(List.filled(1 << 20, 0));
    final answer = await web(maxBytes: 10).ask(at('/video'), reads: false);
    expect(answer.status, 200);
    expect(answer.bytes, isEmpty);
  });

  group('somebody\'s home', () {
    test('is only open to a module that is about something there', () async {
      final near = ModuleRequest(Uri.parse('http://localhost:${site.port}/'));
      await expectLater(
          web().ask(near), fails(contains('in your home network')));
      // Not by a way round either.
      pages['/old'] = leadTo('http://localhost:${site.port}/');
      await expectLater(
          web().ask(at('/old')), fails(contains('in your home network')));
      expect(asked, hasLength(1));
      expect((await web(isAtHome: true).ask(near)).text(), 'fine');
    });

    test('isn\'t open to a name that leads there only later', () async {
      ModuleSite web({required bool usesProxy}) {
        final web = ModuleSite(
          ModuleServer(
            addresses: ModuleAddresses(
                lookUp: (_) async => [InternetAddress('203.0.113.1')]),
            createClient: () => HttpClient()
              ..connectionFactory = (_, _, _) =>
                  Socket.startConnect(InternetAddress.loopbackIPv4, site.port),
            usesProxy: () => usesProxy,
          ),
          isAtHome: false,
        );
        addTearDown(web.close);
        return web;
      }

      final request = ModuleRequest(Uri.parse('http://site.example/'));
      await expectLater(web(usesProxy: false).ask(request),
          fails('A module can\'t ask site.example, which is in your home network'));
      expect(asked, isEmpty);
      // Somebody's own proxy may well be at home.
      expect((await web(usesProxy: true).ask(request)).text(), 'fine');
    });

    test('is told from the rest of the world', () async {
      final addresses = ModuleAddresses(
        lookUp: (host) async => switch (host) {
          'nas.example.com' => [InternetAddress('192.168.1.5')],
          'site.example' => [InternetAddress('203.0.113.1')],
          _ => throw const SocketException('unknown'),
        },
      );
      for (final (host, isAtHome) in [
        ('192.168.1.20', true), ('10.0.0.1', true), ('172.20.0.1', true), //
        ('100.100.0.1', true), ('127.0.0.1', true), ('169.254.1.1', true),
        ('fd00::1', true), ('::ffff:192.168.1.1', true), ('::1', true),
        ('nas', true), ('nas.local', true), ('nas.example.com', true),
        ('172.32.0.1', false), ('100.200.0.1', false), ('8.8.8.8', false),
        ('2001:db8::1', false), ('site.example', false),
        ('unknown.example', false),
      ]) {
        expect(await addresses.isAtHome(host), isAtHome, reason: host);
      }
    });
  });

  group('the file of a module', () {
    ModuleServer server(ModuleAddresses addresses) => ModuleServer(
        addresses: addresses, createClient: HttpClient.new, maxBytes: 1000);

    test('comes from home, or over https', () async {
      expect(
          utf8.decode(await server(const ModuleAddresses())
              .fetch(Uri.parse('$address/'))),
          'fine');
      await expectLater(server(const _Away()).fetch(Uri.parse('$address/')),
          fails(contains('Use https://')));
      await expectLater(
        server(const ModuleAddresses()).fetch(Uri.parse('$address/nothing')),
        throwsA(isA<ModuleFailure>()
            .having((failure) => failure.isMissing, 'isMissing', isTrue)
            .having((failure) => failure.message, 'message',
                'There is nothing at this address')),
      );
      pages['/closed'] = (response) => response.statusCode = 403;
      await expectLater(
          server(const ModuleAddresses()).fetch(Uri.parse('$address/closed')),
          fails(contains('refused to answer (403)')));
      await expectLater(
          server(const _Away()).fetch(Uri.parse('file:///etc/passwd')),
          fails(contains('https://')));
    });

    test('isn\'t taken from somebody who can\'t say who they are', () async {
      final secure = await HttpServer.bindSecure(
          InternetAddress.loopbackIPv4, 0, ownCertificate());
      addTearDown(() => secure.close(force: true));
      secure.listen((request) => request.response.close(), onError: (_) {});
      await expectLater(
        server(const _Away())
            .fetch(Uri.parse('https://127.0.0.1:${secure.port}/')),
        fails(contains('can\'t be trusted')),
      );
    });
  });

  test('has words for whatever goes wrong', () async {
    final browser = web(timeout: const Duration(milliseconds: 300));
    pages['/long'] = (response) => response.write('a' * 2000);
    await expectLater(browser.ask(at('/long')), fails(contains('too long')));

    final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final rude = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(silent.close);
    addTearDown(rude.close);
    silent.listen((_) {});
    rude.listen((socket) => socket.destroy());
    Future<ModuleAnswer> ask(ServerSocket server) => browser
        .ask(ModuleRequest(Uri.parse('http://127.0.0.1:${server.port}/')));
    await expectLater(
        ask(silent), fails('127.0.0.1 takes too long to answer'));
    await expectLater(
        ask(rude), fails('The connection to 127.0.0.1 was lost'));
    await site.close(force: true);
    await expectLater(
        web().ask(at('/')), fails(contains('127.0.0.1 doesn\'t answer')));
  });

  test('remembers what went wrong, for those who aren\'t told', () async {
    final asking = web();
    await asking.ask(at('/'));
    expect(asking.trouble, isNull);
    await asking.ask(at('/nothing'));
    expect(asking.trouble, '127.0.0.1 refused to answer (404)');
    pages['/guarded'] = (response) => response
      ..statusCode = 403
      ..headers.set('cf-mitigated', 'challenge');
    await asking.ask(at('/guarded'));
    expect(asking.trouble, contains('a check that a person is there'));
  });

  group('with the network of the phone', () {
    late _Phone phone;
    setUp(() => phone = _Phone());

    ModuleSite web() => ModuleSite(
        ModuleServer(
          addresses: const _Away(),
          usesProxy: () => false,
          phone: () => phone,
        ),
        isAtHome: false);

    test('cookies are kept and redirects are followed here', () async {
      phone.says = [
        (302, {'Location': '/b'}, [Cookie('a', '1')]),
        (200, {'content-type': 'text/plain; charset=utf-8'}, const []),
      ];
      final answer = await web().ask(ModuleRequest(
          Uri.parse('https://site.example/a'),
          method: 'POST',
          headers: {'referer': 'https://x.example', 'Host': 'y', 'X-B': 'ä€'},
          body: 'q=1'));
      expect(answer.text(), 'POST /a, GET /b');
      expect(answer.address.path, '/b');
      expect(answer.headers, {'Content-Type': 'text/plain; charset=utf-8'});
      final [first, second] = phone.sent;
      expect(first['Content-Type'], 'application/x-www-form-urlencoded');
      expect(first['referer'], 'https://x.example');
      expect(first['User-Agent'], startsWith('Mozilla/5.0'));
      expect(first.keys, isNot(contains('Host')));
      expect(first.keys, isNot(contains('X-B')));
      expect(second['Cookie'], 'a=1');
    });

    test('an answer from home isn\'t handed over', () async {
      phone
        ..says = [(200, const {}, const [])]
        ..from = InternetAddress('::1');
      // Told apart by the address that really answered.
      final asking = ModuleSite(
          ModuleServer(
            addresses: ModuleAddresses(
                lookUp: (_) async => [InternetAddress('93.184.216.34')]),
            usesProxy: () => false,
            phone: () => phone,
          ),
          isAtHome: false);
      await expectLater(
          asking.ask(ModuleRequest(Uri.parse('https://site.example/a'))),
          fails(contains('home network')));
    });
  });
}

/// Answers in place of iOS, with everything that it was asked for so far.
class _Phone extends PhoneWeb {
  _Phone();

  late List<(int, Map<String, String>, List<Cookie>)> says;
  InternetAddress? from;
  final sent = <Map<String, String>>[];
  final _asked = <String>[];

  @override
  Future<PhoneAnswer> ask(
    Uri address, {
    required String method,
    required Map<String, String> headers,
    required Uint8List? body,
    required bool reads,
    required int most,
    required Duration timeout,
  }) async {
    _asked.add('$method ${address.path}');
    sent.add(headers);
    final (status, said, cookies) = says[sent.length - 1];
    return (
      status: status,
      headers: said,
      cookies: cookies,
      body: utf8.encode(_asked.join(', ')),
      from: from,
    );
  }
}
