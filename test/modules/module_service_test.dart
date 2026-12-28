import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/modules/module_error.dart';
import 'package:kazumi/services/modules/module_http_client.dart';
import 'package:kazumi/services/modules/module_models.dart';
import 'package:kazumi/services/modules/module_service.dart';
import 'package:kazumi/services/modules/repo_loader.dart';

import '../support/fake_jellyfin.dart';
import '../support/fake_modules.dart';

void main() {
  late FakeJellyfin jellyfin;
  late FakeCredentials credentials;
  late ModuleService service;

  setUp(() async {
    jellyfin = await FakeJellyfin.start();
    credentials = FakeCredentials()
      ..secrets['jellyfin'] = {'token': 'secret-token'};
    service = ModuleService(http: ModuleHttpClient(), credentials: credentials);
  });
  tearDown(() => jellyfin.stop());

  /// The example of the guide, with something else in one of its requests.
  StarumiModule module({
    Map<String, dynamic>? auth,
    Map<String, dynamic> search = const {},
    Map<String, dynamic> episodes = const {},
    Map<String, dynamic> stream = const {},
    int timeoutSeconds = 5,
  }) {
    final file = exampleFile('jellyfin');
    file['auth'] = auth ?? file['auth'];
    file['source']['timeoutSeconds'] = timeoutSeconds;
    for (final (name, changes) in [
      ('search', search),
      ('episodes', episodes),
      ('stream', stream),
    ]) {
      final Map<String, dynamic> request = file['requests'][name];
      request
        ..addAll({...changes}..remove('mapping'))
        ..['mapping'] = <String, dynamic>{
          ...request['mapping'],
          ...?changes['mapping'],
        };
    }
    return RepoLoader().parseModuleJson(file);
  }

  Map<String, String> values() => {'baseUrl': jellyfin.address};

  Future<List<RemoteShowMatch>> find(StarumiModule module, String title,
          {int? year}) =>
      service.searchShows(
          module: module, nonSecretValues: values(), query: title, year: year);

  Future<List<RemoteEpisodeItem>> episodesOf(
          StarumiModule module, String showId) =>
      service.listEpisodes(
          module: module, nonSecretValues: values(), showId: showId);

  /// The whole way, as the player gets it.
  Future<ResolvedModuleStream> play(StarumiModule module,
          {String episodeId = 'e1'}) async =>
      service.locateStream(
        module: module,
        nonSecretValues: values(),
        stream: await service.resolveStream(
          module: module,
          nonSecretValues: values(),
          showId: 's1',
          episodeId: episodeId,
        ),
      );

  void answer(Object? json, {int status = 200}) =>
      jellyfin.instead = (request) => request.response
        ..statusCode = status
        ..write(jsonEncode(json))
        ..close();

  /// Sends everybody on who asks for a video.
  void sendOn(String leadsTo) => jellyfin.instead = (request) {
        if (request.uri.path != '/Videos/e1/stream') {
          unawaited(jellyfin.respond(request));
          return;
        }
        request.response
          ..statusCode = HttpStatus.found
          ..headers.set('location', leadsTo)
          ..close();
      };

  Matcher fails(String code, {Object message = anything}) => throwsA(
        isA<ModuleException>()
            .having((failure) => failure.code, 'code', code)
            .having((failure) => failure.message, 'message', message),
      );

  const signIn = {'Authorization': 'MediaBrowser Token=secret-token'};

  test('finds shows, their episodes and the videos', () async {
    final shows = await find(module(), 'Frieren: Beyond Journey\'s End');
    expect((shows.single.title, shows.single.year),
        ('Frieren: Beyond Journey\'s End', 2023));
    // Everything arrives the way it was sent.
    expect(jellyfin.asked.last.queryParameters['searchTerm'],
        'Frieren: Beyond Journey\'s End');

    final episodes = await episodesOf(module(), shows.single.showId);
    expect(episodes.map((e) => (e.season, e.episodeNumber, e.title)), [
      (0, 1, 'Recap'),
      (1, 1, 'Part 1'),
      (1, 2, 'Part 2'),
      (1, 3, 'Part 3'),
    ]);
    expect(episodes[1].aired, DateTime.utc(2023, 9, 28));

    final stream = await play(module());
    expect(stream.streamUrl,
        '${jellyfin.address}/Videos/e1/stream?static=true');
    expect(stream.headers, signIn);
    final subtitles = stream.subtitles.single;
    expect(subtitles.url,
        '${jellyfin.address}/Videos/e1/source%20of%20e1/Subtitles/2/Stream.ass');
    expect((subtitles.label, subtitles.language),
        ('English - ASS - External', 'eng'));

    // Without a title, a server shows what it has.
    expect(await find(module(), ''), hasLength(2));
    expect(jellyfin.asked.last.queryParameters, isNot(contains('searchTerm')));
  });

  test('takes the place on the disk of a server for its usual address',
      () async {
    // The format was first written down with this.
    final first = module(stream: {
      'mapping': {'url': 'MediaSources[0].Path', 'headersPath': ''},
    });
    const address = '/Videos/e1/stream?static=true&mediaSourceId=source%20of%20e1';
    for (final onDisk in [null, '/media/anime/1.mkv', r'D:\Anime\1.mkv']) {
      jellyfin.instead = (request) {
        if (!request.uri.path.endsWith('PlaybackInfo')) {
          unawaited(jellyfin.respond(request));
          return;
        }
        request.response
          ..write(jsonEncode({
            'MediaSources': [
              {'Id': 'source of e1', 'Path': ?onDisk},
            ],
          }))
          ..close();
      };
      final stream = await play(first);
      expect(stream.streamUrl, '${jellyfin.address}$address');
      expect(stream.headers, signIn);
    }
    answer({'MediaSources': []});
    await expectLater(play(first), fails('no_video'));
  });

  test('a sign-in that is part of the address goes along everywhere',
      () async {
    final inAddress = module(
      auth: {
        ...exampleFile('jellyfin')['auth'] as Map<String, dynamic>,
        'inject': {'location': 'query', 'name': 'api_key', 'fieldKey': 'token'},
      },
    );
    answer({
      'Items': [
        {'Id': 1, 'Name': 'A'},
      ],
      'MediaSources': [
        {
          'Id': 'x',
          'MediaStreams': [
            {'DeliveryUrl': '/subtitles/1.ass?a=b'},
          ],
        },
      ],
    });
    expect((await find(inAddress, 'a')).single.showId, '1');
    expect(jellyfin.asked.last.queryParameters['api_key'], 'secret-token');
    final stream = await play(inAddress);
    expect(stream.streamUrl,
        '${jellyfin.address}/Videos/e1/stream?static=true&api_key=secret-token');
    expect(stream.subtitles.single.url,
        '${jellyfin.address}/subtitles/1.ass?a=b&api_key=secret-token');
    expect(stream.headers, isEmpty);
  });

  test('leaves out what has nothing in it', () async {
    final asked = module(search: {
      'query': {'year': 'is {{year}}', 'q': '{{query}}', 'kind': 'any'},
      'headers': {'X-User': '{{auth.username}}', 'X-Kind': 'any'},
    });
    answer({});
    expect(await find(asked, 'a'), isEmpty);
    expect(jellyfin.asked.last.queryParameters, {'q': 'a', 'kind': 'any'});
    await find(asked, 'a', year: 2023);
    expect(jellyfin.asked.last.queryParameters['year'], 'is 2023');
  });

  test('reads answers the way other libraries write them', () async {
    final other = module(
      search: {
        'path': 'shows?sort=name',
        'query': <String, dynamic>{},
        'mapping': {
          'itemsPath': '',
          'id': 'ids[1]',
          'title': 'names.en',
          'year': 'began',
        },
      },
      episodes: {
        'path': '/shows/{{showId}}',
        'mapping': {
          'itemsPath': 'data.list',
          'id': 'url',
          'title': 'name',
          'season': 'season',
          'episode': 'number',
          'aired': 'day',
        },
      },
      stream: {
        'path': '/play/{{showId}}/{{episodeId}}',
        'mapping': {
          'url': 'file',
          'headersPath': 'send',
          'headers': {'X-Fixed': 'always', 'X-Read': 'key', 'X-None': ''},
        },
      },
    );
    answer([
      {
        'ids': [1, 22],
        'names': {'en': ' One '},
        'began': '2019-04-06',
      },
      {'ids': [], 'names': {'en': 'Without an id'}},
      {'ids': [1, 2]},
      'nothing',
    ]);
    final show = (await find(other, 'a')).single;
    expect((show.showId, show.title, show.year), ('22', 'One', 2019));
    expect('${jellyfin.asked.last}', '/shows?sort=name');

    answer({
      'data': {
        'list': [
          {'url': 'a b/1.mkv', 'number': '01', 'season': 1.0, 'day': '2019-04-06'},
          {'url': 'a b/2.mkv', 'number': 1.5, 'name': 'Extra'},
        ],
      },
    });
    final episodes = await episodesOf(other, 'x/y');
    expect(jellyfin.asked.last.path, '/shows/x/y');
    expect(episodes.map((e) => (e.episodeId, e.season, e.episodeNumber)),
        [('a b/1.mkv', 1, 1), ('a b/2.mkv', null, null)]);

    answer({
      'file': 'files/1.mkv',
      'key': 5,
      'send': {'Referer': 'https://a.example', 'Host': 'b', 'Count': 2},
    });
    final stream = await play(other, episodeId: 'a b/1.mkv');
    expect(jellyfin.asked.first.path, '/shows');
    expect(stream.streamUrl, '${jellyfin.address}/files/1.mkv');
    expect(stream.headers, {
      'Referer': 'https://a.example',
      'Count': '2',
      'X-Fixed': 'always',
      'X-Read': '5',
      ...signIn,
    });
  });

  test('has words for whatever goes wrong', () async {
    final asked = module(timeoutSeconds: 2);
    answer({'Items': 'none'});
    expect(await find(asked, 'a'), isEmpty);
    answer(null, status: 500);
    await expectLater(
        find(asked, 'a'), fails('http_500', message: contains('(HTTP 500)')));
    for (final status in [401, 403]) {
      answer(null, status: status);
      await expectLater(find(asked, 'a'), fails('auth_rejected'));
    }
    answer(5);
    await expectLater(find(asked, 'a'), fails('invalid_json'));
    jellyfin.instead = (request) => request.response
      ..write('<html>')
      ..close();
    await expectLater(find(asked, 'a'), fails('invalid_json'));
    // It could be a whole video.
    jellyfin.instead = (request) => request.response
      ..add(List.filled(ModuleHttpClient.maxLength + 1, 0x20))
      ..close();
    await expectLater(find(asked, 'a'), fails('too_long'));
    jellyfin.instead = (_) {};
    await expectLater(find(asked, 'a'), fails('timeout'));
    await jellyfin.stop();
    // iOS may keep the app from the network at home.
    await expectLater(find(asked, 'a'),
        fails('network', message: contains('your local network')));

    await credentials.deleteAll();
    await expectLater(find(asked, 'a'), fails('auth_required'));
  });

  group('a server that sends the app on', () {
    late FakeJellyfin other;

    setUp(() async {
      other = await FakeJellyfin.start();
      other.instead = (request) => request.response
        ..write('{"Items": []}')
        ..close();
    });
    tearDown(() => other.stop());

    String elsewhere() => 'http://localhost:${other.port}';

    test('elsewhere, gets no sign-in there', () async {
      jellyfin.instead = (request) => request.response
        ..statusCode = HttpStatus.temporaryRedirect
        ..headers.set('location', '${elsewhere()}${request.uri}')
        ..close();
      expect(await find(module(), 'a'), isEmpty);
      expect(other.asked.single.path, '/Items');
      expect(other.headers, isNot(contains('authorization')));
    });

    test('to a video elsewhere, keeps the sign-in to itself', () async {
      // The player would send it along if it had to follow.
      sendOn('${elsewhere()}/1.mkv?a=b');
      final stream = await play(module());
      expect(stream.streamUrl, '${elsewhere()}/1.mkv?a=b');
      expect(stream.headers, isEmpty);
      expect(other.headers, {'accept': '*/*', 'range': 'bytes=0-0'});

      // On the same server it is needed there as well.
      sendOn('/Videos/f1/stream');
      final moved = await play(module());
      expect(moved.streamUrl, '${jellyfin.address}/Videos/f1/stream');
      expect(moved.headers, signIn);
      expect(jellyfin.headers['authorization'], contains('secret-token'));
    });

    test('in circles, is left alone', () async {
      sendOn('/Videos/e1/stream');
      await expectLater(play(module()), fails('redirects'));
    });

    test('to an address in the internet without https, is left alone',
        () async {
      sendOn('http://video.example/1.mkv');
      await expectLater(play(module()), fails('insecure_url'));
    });
  });

  test('tells nobody but the server itself how people sign in', () async {
    final asked = module(stream: {
      'mapping': {
        'url': 'url',
        'subtitlesPath': 'subtitles',
        'subtitleUrl': 'url',
      },
    });
    final elsewhere = 'http://localhost:${jellyfin.port}';
    // The same computer, but not what was entered.
    answer({
      'url': '$elsewhere/1.mp4?a=b%20c',
      'subtitles': [
        {'url': '$elsewhere/1.ass'},
      ],
    });
    final stream = await play(asked);
    expect(stream.streamUrl, '$elsewhere/1.mp4?a=b%20c');
    expect(stream.headers, isEmpty);
    expect(stream.subtitles.single.url, '$elsewhere/1.ass');
    expect(jellyfin.asked.last.path, '/1.mp4');
    expect(jellyfin.headers, isNot(contains('authorization')));

    // The player asks for subtitles in the same way as for the video.
    answer({
      'url': '/1.mp4',
      'subtitles': [
        {'url': '$elsewhere/1.ass'},
        {'url': '/2.ass'},
      ],
    });
    final own = await play(asked);
    expect(own.headers, signIn);
    expect(own.subtitles.single.url, '${jellyfin.address}/2.ass');

    for (final (url, code) in [
      ('', 'no_video'),
      ('http://video.example/1.mp4', 'insecure_url'),
      ('file:///etc/passwd', 'invalid_url'),
    ]) {
      answer({'url': url});
      await expectLater(play(asked), fails(code), reason: url);
    }
    answer({});
    await expectLater(
      play(module(stream: {
        'mapping': {'url': 'https://a.example/?key={{auth.token}}'},
      })),
      fails('leaks_sign_in'),
    );
  });

  test('says who doesn\'t let the app have a video', () async {
    final other = await FakeJellyfin.start();
    addTearDown(other.stop);
    final elsewhere = module(stream: {
      'mapping': {'url': 'http://localhost:${other.port}/{{episodeId}}'},
    });
    // Nobody has been signed out of the module's own server by this.
    for (final status in [401, 403]) {
      other.instead = (request) => request.response
        ..statusCode = status
        ..close();
      await expectLater(
        play(elsewhere),
        fails('refused', message: contains('on another server, localhost')),
      );
    }
    jellyfin.missing = {'e2'};
    final gone = await service.resolveStream(
        module: module(),
        nonSecretValues: values(),
        showId: 's1',
        episodeId: 'e1');
    jellyfin.missing = {'e1'};
    await expectLater(
      service.locateStream(
          module: module(), nonSecretValues: values(), stream: gone),
      fails('no_video', message: contains('no video where the module says')),
    );
    jellyfin.token = 'another';
    await expectLater(play(module()), fails('auth_rejected'));
  });
}
