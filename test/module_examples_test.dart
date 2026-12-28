import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/modules/module_client.dart';
import 'package:kazumi/services/modules/module_failure.dart';
import 'package:kazumi/services/modules/module_link.dart';
import 'package:kazumi/services/modules/module_server.dart';

import 'support/fake_jellyfin.dart';
import 'support/real_javascript.dart';

/// The examples of the guide, and a module of each other kind, run from
/// beginning to end: with the engine that iOS has, over the network of this
/// computer.
void main() {
  const server = ModuleServer(createClient: HttpClient.new);

  /// Starts a module that was chosen from Files.
  Future<ModuleClient> open(String json, String script) async {
    final found = await const ModuleLink(server).read({
      'module.json': utf8.encode(json),
      'module.js': utf8.encode(script),
    });
    final site = await server.siteOf(found.module);
    final engine = await startScript(found.script, ask: site.ask);
    final client = ModuleClient(found.module, engine, site)..check();
    addTearDown(client.close);
    return client;
  }

  /// Starts the example [name], filled in as the guide says it.
  Future<ModuleClient> start(String name, Map<String, String> filledIn) {
    String text(String file) {
      var text = File('docs/modules/$file').readAsStringSync();
      for (final MapEntry(:key, :value) in filledIn.entries) {
        text = text.replaceAll(key, value);
      }
      return text;
    }

    return open(text('$name.json'), text('$name.js'));
  }

  group('Jellyfin', () {
    late FakeJellyfin jellyfin;
    setUp(() async => jellyfin = await FakeJellyfin.start());
    tearDown(() => jellyfin.stop());

    Future<ModuleClient> filledIn({String key = FakeJellyfin.key}) =>
        start('jellyfin', {
          'http://192.168.1.20:8096': jellyfin.address,
          'const key = \'\'': 'const key = \'$key\'',
        });

    test('finds a show, its episodes and the video', () async {
      final client = await filledIn();
      final show = (await client.find('Frieren: Beyond Journey\'s End')).single;
      expect(show.title, 'Frieren: Beyond Journey\'s End (2023)');
      expect(show.year, 2023);
      // Everything arrives the way it was sent.
      expect(jellyfin.asked.last.queryParameters['SearchTerm'],
          'Frieren: Beyond Journey\'s End');
      expect(await client.yearOf(show), 2023);

      final episodes = await client.episodesOf(show);
      expect(
        episodes.map((episode) =>
            (episode.season, episode.number, episode.title, episode.id)),
        [
          (0, 1, 'Recap', 'e0'),
          (1, 1, 'Part 1', 'e1'),
          (1, 2, 'Part 2', 'e2'),
          (1, 3, 'Part 3', 'e3'),
        ],
      );

      final stream = (await client.streamsOf(episodes[1])).single;
      expect(
        '${stream.address}',
        '${jellyfin.address}/Videos/e1/stream?static=true'
        '&mediaSourceId=source%20of%20e1',
      );
      expect(stream.name, '1080p');
      expect(stream.headers['Authorization'], contains('secret-key'));
      final subtitles = stream.subtitles.single;
      expect((subtitles.label, subtitles.language),
          ('English - ASS - External', 'eng'));
      expect('${subtitles.address}',
          '${jellyfin.address}/Videos/e1/source%20of%20e1/Subtitles/2/Stream.ass');
      await client.look(stream);
    });

    test('has films, with one episode', () async {
      final client = await filledIn();
      final film = (await client.find('Your Name')).single;
      final episode = (await client.episodesOf(film)).single;
      expect((episode.number, episode.id), (1, 'f1'));
      expect('${(await client.streamsOf(episode)).single.address}',
          contains('/Videos/f1/stream'));
    });

    test('says when the key is wrong', () async {
      final client = await filledIn(key: 'another');
      await expectLater(
        client.find('a'),
        throwsA(isA<ModuleFailure>().having((failure) => failure.message,
            'message', 'The server doesn\'t know this key')),
      );
    });
  }, skip: needsJavaScript);

  test('a folder that a computer shares', () async {
    final folders = {
      '/': ['[A] Mob Psycho 100 [BD 1080p]/', '[Oshi No Ko]/', 'notes.txt'],
      '/%5BA%5D%20Mob%20Psycho%20100%20%5BBD%201080p%5D/': [
        '[A] Mob Psycho 100 - 02 [1080p].mkv',
        '[A] Mob Psycho 100 - 02 [1080p].en.ass',
        '[A] Mob Psycho 100 - 01 [1080p].mkv',
        '[A] Mob Psycho 100 - 01 [1080p].ass',
      ],
    };
    final computer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => computer.close(force: true));
    computer.listen((request) {
      final names = folders[request.uri.path];
      request.response
        ..statusCode = names == null ? 404 : 200
        // Caddy sends a page to those who don't ask for this.
        ..write(request.headers.value('accept') != 'application/json'
            ? '<html>'
            : jsonEncode([
                for (final name in names ?? const []) {'name': name},
              ]))
        ..close();
    });
    final address = 'http://127.0.0.1:${computer.port}';
    final client =
        await start('folder', {'http://192.168.1.20:8080': address});

    final shows = await client.find('Mob Psycho 100');
    expect(shows.map((show) => show.title), ['Mob Psycho 100', '[Oshi No Ko]']);
    final episodes = await client.episodesOf(shows.first);
    expect(episodes.map((episode) => (episode.season, episode.number)),
        [(null, 1), (null, 2)]);
    final stream = (await client.streamsOf(episodes.last)).single;
    expect(Uri.decodeComponent(stream.address.path),
        '/[A] Mob Psycho 100 [BD 1080p]/[A] Mob Psycho 100 - 02 [1080p].mkv');
    // Only its own.
    final subtitles = stream.subtitles.single;
    expect(subtitles.label, 'en');
    expect(Uri.decodeComponent(subtitles.address.path),
        '/[A] Mob Psycho 100 [BD 1080p]/[A] Mob Psycho 100 - 02 [1080p].en.ass');

    // Somebody has given the file another name since.
    folders[folders.keys.last] = [];
    await expectLater(
      client.streamsOf(episodes.first),
      throwsA(isA<ModuleFailure>()
          .having((failure) => failure.isMissing, 'isMissing', isTrue)),
    );
  }, skip: needsJavaScript);

  test('a script that only reads the pages it gets', () async {
    final site = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => site.close(force: true));
    final asked = <Uri>[];
    site.listen((request) {
      asked.add(request.uri);
      request.response
        ..headers.contentType = ContentType.html
        ..write(switch (request.uri.path) {
          '/search' => '''
            <a class="show" href="/show/1"><img src="/1.jpg"><b>Tom &amp; Jerry</b></a>
            <a class="show" href="/show/2"><img src="/2.jpg"><b>Café ☕</b></a>''',
          '/show/1' => '<p>Aired: Feb 10, 1940</p>'
              '<a class="ep" href="/watch/2">2</a><a class="ep" href="/watch/1">1</a>',
          '/watch/1' => '<script>const player = "/player/1";</script>',
          '/player/1' => '{"file": "/media/1.m3u8"}',
          _ => '',
        })
        ..close();
    });
    final address = 'http://127.0.0.1:${site.port}';
    final client = await open(
      jsonEncode({
        'sourceName': 'Pages',
        'baseUrl': address,
        'searchBaseUrl': '$address/search?q=%s',
        'scriptUrl': '$address/script.js',
        'streamAsyncJS': true,
      }),
      r'''
function searchResults(html) {
  const found = [];
  const show = /<a class="show" href="(.*?)"><img src="(.*?)"><b>(.*?)<\/b>/g;
  let match;
  while ((match = show.exec(html)) !== null) {
    found.push({ title: match[3], image: match[2], href: match[1] });
  }
  return found;
}
function extractDetails(html) {
  return [{ description: '', aliases: '', airdate: html.match(/Aired: (.*?)</)[1] }];
}
function extractEpisodes(html) {
  return [...html.matchAll(/<a class="ep" href="(.*?)">(\d+)</g)]
      .map((match) => ({ href: match[1], number: match[2] }));
}
async function extractStreamUrl(html) {
  const path = html.match(/player = "(.*?)"/)[1];
  const player = await fetch('SITE' + path);
  return 'SITE' + JSON.parse(player).file;
}
'''.replaceAll('SITE', address),
    );
    final shows = await client.find('tom & jerry');
    expect(shows.map((show) => (show.title, show.id)),
        [('Tom & Jerry', '/show/1'), ('Café ☕', '/show/2')]);
    expect(asked.single.queryParameters, {'q': 'tom & jerry'});
    expect(await client.yearOf(shows.first), 1940);
    final episodes = await client.episodesOf(shows.first);
    expect(episodes.map((episode) => (episode.number, episode.id)),
        [(1, '/watch/1'), (2, '/watch/2')]);
    final stream = (await client.streamsOf(episodes.first)).single;
    expect('${stream.address}', '$address/media/1.m3u8');
    expect(stream.headers['Referer'], '$address/');
  }, skip: needsJavaScript);
}
