import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/modules/module_client.dart';
import 'package:kazumi/services/modules/module_definition.dart';
import 'package:kazumi/services/modules/module_server.dart';

import 'support/fake_jellyfin.dart';
import 'support/own_certificates.dart';

/// Takes every server for one somewhere in the internet.
class _Away extends ModuleAddresses {
  const _Away();

  @override
  Future<bool> isAtHome(String host) async => false;
}

ModuleDefinition example(String name) => ModuleDefinition.read(
    jsonDecode(File('docs/modules/$name.json').readAsStringSync()));

void main() {
  late FakeJellyfin jellyfin;
  final module = example('jellyfin');

  setUp(() async => jellyfin = await FakeJellyfin.start());
  tearDown(() => jellyfin.stop());

  ModuleClient client({
    Map<String, String> account = const {},
    Duration timeout = const Duration(seconds: 5),
    int maxBytes = 1024 * 1024,
    ModuleDefinition? of,
    ModuleAddresses addresses = const ModuleAddresses(),
    bool isSigningIn = false,
  }) =>
      ModuleClient(
        of ?? module,
        server: ModuleServer(
          addresses: addresses,
          createClient: HttpClient.new,
          timeout: timeout,
          maxBytes: maxBytes,
        ),
        device: 'phone 1',
        account: account,
        isSigningIn: isSigningIn,
      );

  Future<Map<String, String>> signIn({String password = 'pass word'}) =>
      client().signIn({
        // The way it stands in the address bar of a browser.
        'server': '${jellyfin.address}/web/#/home.html',
        'username': ' kaito ',
        'password': password,
      });

  Matcher fails(Object message, {bool needsSignIn = false}) => throwsA(
        isA<ModuleFailure>()
            .having((failure) => failure.message, 'message', message)
            .having((failure) => failure.needsSignIn, 'needsSignIn',
                needsSignIn),
      );

  test('signs in and keeps what the server gives, not the password', () async {
    final account = await signIn();
    expect(account, {
      'server': jellyfin.address,
      'username': 'kaito',
      'token': 'secret-token',
      'userId': 'u1',
    });
    expect(jellyfin.headers['authorization'], contains('DeviceId="phone 1"'));
    expect(jellyfin.headers['content-type'], startsWith('application/json'));
  });

  test('says when something is missing or wrong', () async {
    await expectLater(client().signIn({'server': jellyfin.address}),
        fails('Fill in “Username”'));
    await expectLater(client().signIn({'server': 'my server', 'username': 'a'}),
        fails(contains('isn\'t the address of a server')));
    await expectLater(signIn(password: 'wrong'),
        fails(contains('doesn\'t accept this')));
  });

  test('finds shows, their episodes and the videos', () async {
    final asked = client(account: await signIn());

    final shows = await asked.find('Frieren: Beyond Journey\'s End');
    expect(shows.single.title, 'Frieren: Beyond Journey\'s End');
    expect((shows.single.year, shows.single.isFilm), (2023, false));
    // Everything arrives the way it was sent.
    expect(jellyfin.asked.last.queryParameters['searchTerm'],
        'Frieren: Beyond Journey\'s End');

    final episodes = await asked.episodesOf(shows.single);
    expect(episodes.map((e) => (e.season, e.number, e.title)), [
      (0, 1, 'Recap'),
      (1, 1, 'Part 1'),
      (1, 2, 'Part 2'),
      (1, 3, 'Part 3'),
    ]);
    expect(episodes[1].aired, DateTime.utc(2023, 9, 28));

    final stream = await asked.play(shows.single, episodes[1]);
    expect(
      '${stream.address}',
      '${jellyfin.address}/Videos/e1/stream?static=true'
      '&mediaSourceId=source%20of%20e1',
    );
    expect(stream.headers['Authorization'], contains('Token="secret-token"'));
    final subtitles = stream.subtitles.single;
    expect('${subtitles.address}',
        '${jellyfin.address}/Videos/e1/source%20of%20e1/Subtitles/2/Stream.ass');
    expect((subtitles.label, subtitles.language),
        ('English - ASS - External', 'eng'));

    // Without a title, a server shows what it has.
    expect(await asked.find(''), hasLength(2));
  });

  test('speaks to Emby as well', () async {
    final emby = example('emby');
    final account = await client(of: emby).signIn({
      'server': '${jellyfin.address}/web/index.html#!/home',
      'username': 'kaito',
      'password': 'pass word',
    });
    expect(account.keys, ['server', 'username', 'token', 'userId']);
    final asked = client(of: emby, account: account);

    final show = (await asked.find('Frieren')).single;
    // Emby lists the episodes it has no video of, too.
    final episodes = await asked.episodesOf(show);
    expect(episodes.map((e) => e.id), ['e0', 'e1', 'e2', 'e3']);

    final stream = await asked.play(show, episodes[1]);
    expect(stream.address.path, '/Videos/e1/stream');
    expect(stream.address.queryParameters,
        {'Static': 'true', 'MediaSourceId': 'source of e1'});
    expect(stream.headers['Authorization'], contains('Token="secret-token"'));
    expect(stream.subtitles.single.address.path,
        '/Videos/e1/source%20of%20e1/Subtitles/2/Stream.ass');
  });

  test('a film is its only episode', () async {
    final asked = client(account: await signIn());
    final film = (await asked.find('Your Name')).single;
    expect(film.isFilm, isTrue);
    final before = jellyfin.asked.length;
    final episode = (await asked.episodesOf(film)).single;
    expect(jellyfin.asked.length, before);
    expect((episode.number, episode.season), (1, null));
    expect('${(await asked.play(film, episode)).address}',
        contains('/Videos/f1/stream'));
  });

  test('asks to sign in again when the server has forgotten the phone',
      () async {
    final asked = client(account: await signIn());
    jellyfin.token = 'another';
    await expectLater(
        asked.find('a'), fails('The server has signed you out', needsSignIn: true));
  });

  test('has words for whatever goes wrong', () async {
    final asked = client(
      account: await signIn(),
      timeout: const Duration(milliseconds: 300),
      maxBytes: 1000,
    );
    void answer(int status, String text) => jellyfin.instead = (request) {
          request.response
            ..statusCode = status
            ..write(text)
            ..close();
        };

    answer(200, '<html>');
    await expectLater(asked.find('a'), fails(contains('can\'t be read')));
    answer(200, '{"Items": "none"}');
    expect(await asked.find('a'), isEmpty);
    answer(200, '"${'a' * 2000}"');
    await expectLater(asked.find('a'), fails(contains('too long')));
    answer(500, '');
    await expectLater(asked.find('a'), fails(contains('(500)')));
    answer(404, '');
    await expectLater(asked.find('a'), fails(contains('may be wrong')));
    jellyfin.instead = (_) {};
    await expectLater(asked.find('a'), fails(contains('too long to answer')));
    await jellyfin.stop();
    await expectLater(asked.find('a'), fails(contains('doesn\'t answer')));
  });

  group('a server that sends the app on', () {
    test('gets a sign-in at its new place', () async {
      jellyfin.instead = (request) {
        jellyfin.instead = null;
        request.response
          ..statusCode = HttpStatus.movedPermanently
          ..headers.set('location', '/Users/AuthenticateByName')
          ..close();
      };
      expect(await signIn(), containsPair('token', 'secret-token'));
    });

    test('elsewhere gets neither a password nor a token there', () async {
      final account = await signIn();
      final other = await FakeJellyfin.start();
      addTearDown(other.stop);
      final elsewhere = 'http://localhost:${Uri.parse(other.address).port}';
      void sendOn(HttpRequest request) => request.response
        ..statusCode = HttpStatus.temporaryRedirect
        ..headers.set('location', '$elsewhere${request.uri}')
        ..close();

      jellyfin.instead = sendOn;
      await expectLater(signIn(), fails(contains('moved to localhost')));
      expect(other.asked, isEmpty);

      await expectLater(client(account: account).find('a'),
          fails('The server has signed you out', needsSignIn: true));
      expect(other.asked, hasLength(1));
      expect(other.headers, isNot(contains('authorization')));
    });

    test('to a video elsewhere keeps the token to itself', () async {
      final other = await FakeJellyfin.start();
      addTearDown(other.stop);
      other.instead = (request) => request.response
        ..write('a video')
        ..close();
      final elsewhere = 'http://localhost:${Uri.parse(other.address).port}';
      final asked = client(account: await signIn());
      const film = ModuleShow({'id': 'f1', 'title': 'Film'}, isFilm: true);
      Future<ModuleStream> play(String leadsTo) {
        jellyfin.instead = (request) {
          if (request.uri.path != '/Videos/f1/stream') {
            unawaited(jellyfin.respond(request));
            return;
          }
          request.response
            ..statusCode = HttpStatus.found
            ..headers.set('location', leadsTo)
            ..close();
        };
        return asked.play(film, ModuleEpisode(film.values, number: 1));
      }

      // The player would send the token along if it had to follow.
      final stream = await play('$elsewhere/1.mkv?a=b');
      expect('${stream.address}', '$elsewhere/1.mkv?a=b');
      expect(stream.headers, isEmpty);
      expect('${other.asked.single}', '/1.mkv?a=b');
      expect(other.headers, {'accept': '*/*', 'range': 'bytes=0-0'});

      // On the same server it is needed there as well.
      final moved = await play('/Videos/f2/stream');
      expect('${moved.address}', '${jellyfin.address}/Videos/f2/stream');
      expect(moved.headers['Authorization'], contains('Token="secret-token"'));
      expect(jellyfin.asked.last.path, '/Videos/f2/stream');
      expect(jellyfin.headers['authorization'], contains('secret-token'));
    });

    test('in circles is left alone', () async {
      final account = await signIn();
      jellyfin.instead = (request) => request.response
        ..statusCode = HttpStatus.found
        ..headers.set('location', '${request.uri}')
        ..close();
      await expectLater(
          client(account: account).find('a'), fails(contains('circles')));
    });
  });

  test('gives its token to nobody but the server itself', () async {
    final json = jsonDecode(
        File('docs/modules/jellyfin.json').readAsStringSync()) as Map;
    json['requests']['play'] = {
      'path': '/Items/{episode.id}/PlaybackInfo',
      'keep': {'url': 'MediaSources[0].Id'},
      'address': '{play.url}',
    };
    final asked = client(
        account: await signIn(), of: ModuleDefinition.read(json));
    const film = ModuleShow({'id': 'f1', 'title': 'Film'}, isFilm: true);
    Future<ModuleStream> play(String address) {
      jellyfin.instead = (request) => request.response
        ..write(jsonEncode({
          'MediaSources': [
            {'Id': address},
          ],
        }))
        ..close();
      return asked.play(film, ModuleEpisode(film.values, number: 1));
    }

    // The same computer, but not what was entered.
    final elsewhere =
        'http://localhost:${Uri.parse(jellyfin.address).port}/1.mp4?a=b%20c';
    final stream = await play(elsewhere);
    expect('${stream.address}', elsewhere);
    expect(stream.headers, isEmpty);
    expect(jellyfin.asked.last.path, '/1.mp4');
    expect(jellyfin.headers, isNot(contains('authorization')));
    // Addresses are often given without the server.
    final own = await play('files/1.mp4');
    expect('${own.address}', '${jellyfin.address}/files/1.mp4');
    expect(own.headers, isNotEmpty);
    await expectLater(play(''), fails(contains('where the video is')));
    await expectLater(play('file:///etc/passwd'), fails(contains('https://')));
  });

  test('says who doesn\'t let the app have a video', () async {
    final account = await signIn();
    const film = ModuleShow({'id': 'f1', 'title': 'Film'}, isFilm: true);
    Future<ModuleStream> play(String address, int status) {
      final json = jsonDecode(
          File('docs/modules/jellyfin.json').readAsStringSync()) as Map;
      json['requests']['play'] = {'address': address};
      jellyfin.instead = (request) => request.response
        ..statusCode = status
        ..close();
      return client(account: account, of: ModuleDefinition.read(json))
          .play(film, ModuleEpisode(film.values, number: 1));
    }

    final elsewhere =
        'http://localhost:${Uri.parse(jellyfin.address).port}/{episode.id}';
    // Nobody has been signed out of the module's own server by this.
    for (final status in [401, 403]) {
      await expectLater(play(elsewhere, status),
          fails(contains('on another server, localhost, which')));
    }
    await expectLater(play('/{episode.id}', 401),
        fails('The server has signed you out', needsSignIn: true));
    await expectLater(play('/{episode.id}', 403), fails(contains('allowed')));
    await expectLater(play('/{episode.id}', 404),
        fails('There is no video where the module says that it is'));
  });

  test('leaves out what has nothing in it', () async {
    final json = jsonDecode(
        File('docs/modules/jellyfin.json').readAsStringSync()) as Map;
    json['headers'] = {'Authorization': 'Bearer {username}'};
    (json['requests']['find']['query'] as Map)
      ..['year'] = 'is {year}'
      ..['kind'] = 'any';
    final asked = client(
      account: {...await signIn(), 'username': ''},
      of: ModuleDefinition.read(json),
    );
    jellyfin.instead = (request) => request.response
      ..write('{}')
      ..close();
    await asked.find('a');
    expect(jellyfin.headers, isNot(contains('authorization')));
    expect(jellyfin.asked.last.queryParameters, contains('kind'));
    expect(jellyfin.asked.last.queryParameters, isNot(contains('year')));
    await asked.find('a', year: 2023);
    expect(jellyfin.asked.last.queryParameters['year'], 'is 2023');
  });

  test('plays from a folder that a computer shares', () async {
    // What Caddy answers.
    Map<String, dynamic> entry(String name) => {
          'name': name,
          'size': 2,
          'url': './${Uri.encodeComponent(name)}',
          'is_dir': name.endsWith('/'),
        };
    jellyfin.instead = (request) => request.response
      ..write(jsonEncode([
        for (final name in switch (request.uri.path) {
          '/' => ['Mob Psycho 100/', 'notes.txt'],
          _ => [
              '[A] Mob Psycho 100 - 02 [1080p].mkv',
              '[A] Mob Psycho 100 - 02 [1080p].ass',
              '[A] Mob Psycho 100 - 01 [1080p].mkv',
              '[A] Mob Psycho 100 - 01 [1080p].ass',
            ],
        })
          entry(name),
      ]))
      ..close();
    final folder = example('folder');
    final account = await client(of: folder).signIn(
        {'server': jellyfin.address.replaceFirst('http://', '')});
    expect(account, {'server': jellyfin.address});
    final asked = client(of: folder, account: account);
    final show = (await asked.find('Mob Psycho 100')).single;
    expect(show.title, 'Mob Psycho 100');
    final episodes = await asked.episodesOf(show);
    expect(jellyfin.asked.last.path, '/Mob%20Psycho%20100/');
    expect(episodes.map((episode) => episode.number), [2, 1]);
    final stream = await asked.play(show, episodes.first);
    expect(
      Uri.decodeComponent(stream.address.path),
      '/Mob Psycho 100/[A] Mob Psycho 100 - 02 [1080p].mkv',
    );
    expect(stream.headers, isEmpty);
    // Only its own subtitles.
    expect(Uri.decodeComponent(stream.subtitles.single.address.path),
        '/Mob Psycho 100/[A] Mob Psycho 100 - 02 [1080p].ass');

    // Somebody has given the file another name since.
    jellyfin.instead = (request) => request.response
      ..statusCode = HttpStatus.notFound
      ..close();
    await expectLater(
      asked.play(show, episodes.first),
      throwsA(isA<ModuleFailure>()
          .having((failure) => failure.isMissing, 'isMissing', isTrue)),
    );
  });

  group('a server that isn\'t safe to talk to', () {
    Map<String, String> entered(String server) =>
        {'server': server, 'username': 'kaito', 'password': 'pass word'};

    Future<ModuleDoubt> doubtAbout(String server,
        {ModuleTrust? trust,
        ModuleAddresses addresses = const ModuleAddresses()}) async {
      try {
        await client(
          account: trust?.entry ?? const {},
          addresses: addresses,
          isSigningIn: true,
        ).signIn(entered(server));
      } on ModuleDoubt catch (doubt) {
        return doubt;
      }
      fail('Nobody was asked about $server');
    }

    test('without https is only told something when people agree', () async {
      const away = _Away();
      for (final typed in [
        '127.0.0.1:${jellyfin.port}',
        'http://127.0.0.1:${jellyfin.port}',
        'https://127.0.0.1:${jellyfin.port}/web/index.html',
      ]) {
        final doubt = await doubtAbout(typed, addresses: away);
        expect(doubt.message, '127.0.0.1 doesn\'t use https');
        expect(doubt.trust.isPlain, isTrue);
        // It was only asked whether it is there.
        expect(jellyfin.asked.toSet(), {Uri.parse('/')});
        expect(jellyfin.headers.keys, isNot(contains('authorization')));

        final account = await client(
          account: doubt.trust.entry,
          addresses: away,
          isSigningIn: true,
        ).signIn(entered(typed));
        expect(account['server'], jellyfin.address);
        expect(account['token'], 'secret-token');

        final signedIn = client(account: account, addresses: away);
        final show = (await signedIn.find('Frieren')).first;
        final episodes = await signedIn.episodesOf(show);
        final stream = await signedIn.play(show, episodes.first);
        expect('${stream.address}', startsWith(jellyfin.address));

        // The same account without what was agreed to, and another server.
        await expectLater(
          client(account: {...account}..remove(doubt.trust.entry.keys.single),
                  addresses: away)
              .find('Frieren'),
          fails(contains('Use https://')),
        );
        await expectLater(
          client(account: {...account, 'server': 'http://127.0.0.1:1'},
                  addresses: away)
              .find('Frieren'),
          fails(contains('Use https://')),
        );
        jellyfin.asked.clear();
      }
    });

    test('is not taken for one that is off', () async {
      final address = '127.0.0.1:${jellyfin.port}';
      await jellyfin.stop();
      await expectLater(
        client(addresses: const _Away(), isSigningIn: true)
            .signIn(entered(address)),
        fails(contains('doesn\'t answer')),
      );
    });

    test('shows its own certificate, and no other one will do', () async {
      final own = await FakeJellyfin.start(certificate: ownCertificate());
      final doubt = await doubtAbout(own.address);
      expect(doubt.message, contains('certificate'));
      expect(doubt.trust.isPlain, isFalse);
      expect(own.asked, isEmpty);

      final account =
          await client(account: doubt.trust.entry, isSigningIn: true)
              .signIn(entered(own.address));
      expect(await client(account: account).find('Frieren'), isNotEmpty);
      await own.stop();

      // Somebody else in its place.
      final other = await FakeJellyfin.start(
          certificate: ownCertificate(another: true), port: own.port);
      addTearDown(other.stop);
      await expectLater(client(account: account).find('Frieren'),
          fails(contains('another certificate')));
      expect(other.asked, isEmpty);
      final again = await doubtAbout(own.address, trust: doubt.trust);
      expect(again.trust.certificate, isNot(doubt.trust.certificate));
    });

    test('is trusted for itself only', () async {
      final own = await FakeJellyfin.start(certificate: ownCertificate());
      final other = await FakeJellyfin.start(certificate: ownCertificate());
      addTearDown(own.stop);
      addTearDown(other.stop);
      final trust = (await doubtAbout(own.address)).trust;
      final about = await doubtAbout(other.address, trust: trust);
      expect(about.trust.server, '127.0.0.1:${other.port}');
      // What was agreed to for another server isn't kept.
      expect(
        await client(account: trust.entry, isSigningIn: true)
            .signIn(entered(jellyfin.address)),
        isNot(contains(trust.entry.keys.single)),
      );
    });
  });

  group('an address', () {
    ModuleAddresses with_(Map<String, String> hosts) => ModuleAddresses(
          lookUp: (host) async => [
            if (hosts[host] case final address?)
              InternetAddress(address)
            else
              throw const SocketException('unknown'),
          ],
        );
    final addresses = with_({
      'jellyfin.example.com': '203.0.113.5',
      'home.example.com': '192.168.1.5',
    });

    test('is read the way people type it', () async {
      Future<String?> read(String text) async =>
          (await addresses.read(text, until: '/web'))?.toString();
      expect(await read(' 192.168.1.5:8096 '), 'http://192.168.1.5:8096');
      expect(await read('nas:8096/'), 'http://nas:8096');
      expect(await read('home.example.com'), 'http://home.example.com');
      expect(await read('jellyfin.example.com'),
          'https://jellyfin.example.com');
      expect(await read('http://jellyfin.example.com:8096'),
          'https://jellyfin.example.com:8096');
      expect(
        await read('https://jellyfin.example.com/media/web/index.html?a#!/b'),
        'https://jellyfin.example.com/media',
      );
      expect(await read('ftp://nas'), isNull);
      expect(await read('two words'), isNull);
      expect(await read(''), isNull);
    });

    test('without encryption has to be at home', () async {
      Future<void> check(String address) =>
          addresses.check(Uri.parse(address));
      await check('https://jellyfin.example.com');
      await check('http://192.168.1.5:8096');
      await check('http://nas.local');
      await check('http://home.example.com');
      await check('http://[fd12::1]:8096');
      await expectLater(check('http://jellyfin.example.com'),
          fails(contains('Use https:// for jellyfin.example.com')));
      await expectLater(check('http://unknown.example.com'),
          fails(contains('Use https://')));
      await expectLater(check('http://8.8.8.8'), fails(anything));
      await expectLater(check('http://[2001:db8::1]'), fails(anything));
      await expectLater(check('file:///etc/passwd'), fails(anything));
    });

    test('belongs to a home network or not', () {
      bool isPrivate(String address) =>
          ModuleAddresses.isPrivate(InternetAddress(address));
      for (final address in [
        '10.0.0.1', '172.16.0.1', '172.31.255.1', '192.168.0.1', //
        '169.254.1.1', '100.64.0.1', '127.0.0.1', '::1', 'fe80::1', 'fd00::1',
        '::ffff:192.168.0.1',
      ]) {
        expect(isPrivate(address), isTrue, reason: address);
      }
      for (final address in [
        '172.32.0.1', '192.169.0.1', '100.128.0.1', '1.1.1.1', //
        '2606:4700::1111', '::ffff:1.1.1.1',
      ]) {
        expect(isPrivate(address), isFalse, reason: address);
      }
    });
  });
}
