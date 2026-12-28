import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/modules/module_client.dart';
import 'package:kazumi/services/modules/module_definition.dart';
import 'package:kazumi/services/modules/module_engine.dart';
import 'package:kazumi/services/modules/module_failure.dart';
import 'package:kazumi/services/modules/module_server.dart';
import 'package:kazumi/services/modules/module_web.dart';

import 'support/fake_modules.dart';

/// Says whatever a test wants a script to say.
class _Script implements ModuleEngine {
  _Script(this.says, {this.isAsync = true});

  /// By the function. Text is said as it is, and the rest as JSON.
  final Map<String, Object?> says;
  final bool isAsync;
  final asked = <String>[];

  @override
  Map<String, bool> get functions =>
      {for (final name in says.keys) name: isAsync};

  @override
  final lacks = <String>{};

  @override
  String? complaint;

  /// What it asks for and doesn't get while it is called.
  String? misses;

  /// What it writes down while it is called.
  String? complains;

  @override
  bool get isRunning => true;

  @override
  Future<String> call(String function, List<Object?> words) async {
    asked.add('${words.single}');
    if (misses case final name?) lacks.add(name);
    complaint = complains;
    return switch (says[function]) {
      final Exception problem => throw problem,
      final String text => text,
      final json => jsonEncode(json),
    };
  }

  @override
  void close() {}
}

/// Answers with the address that was asked for.
class _Web extends ModuleSite {
  _Web() : super(const ModuleServer(), isAtHome: false);

  int status = 200;
  final asked = <ModuleRequest>[];

  @override
  Future<ModuleAnswer> ask(ModuleRequest request, {bool reads = true}) async {
    asked.add(request);
    return ModuleAnswer(
      status: status,
      address: request.address,
      headers: const {},
      bytes: utf8.encode('page of ${request.address}'),
    );
  }
}

void main() {
  late _Web web;
  setUp(() => web = _Web());

  ModuleClient client(_Script script, {Map<String, Object?> more = const {}}) =>
      ModuleClient(
        ModuleDefinition.read(moduleFile('Test', more: more),
            address: Uri.parse('https://example.com/test.json')),
        script,
        web,
      );

  ModuleClient saying(String function, Object? json) =>
      client(_Script({function: json}));

  Matcher fails(Object message, {bool? isMissing}) {
    final failure = isA<ModuleFailure>()
        .having((failure) => failure.message, 'message', message);
    return throwsA(isMissing == null
        ? failure
        : failure.having(
            (failure) => failure.isMissing, 'isMissing', isMissing));
  }

  const show = ModuleShow(id: '/show', title: 'Show');
  const episode = ModuleEpisode(id: '/episode', number: 1);

  test('says what a script needs to have', () {
    void check(Map<String, Object?> says,
            {bool isAsync = true, Map<String, Object?> more = const {}}) =>
        client(_Script(says, isAsync: isAsync), more: more).check();
    const all = {
      'searchResults': [], 'extractEpisodes': [], 'extractStreamUrl': '', //
    };
    check(all);
    expect(() => check({...all}..remove('extractStreamUrl')),
        fails(contains('has no extractStreamUrl')));
    // The app has to know where the site looks for a title.
    check(all, more: {'asyncJS': false});
    for (final (isAsync, more) in [
      (true, {'asyncJS': false, 'searchBaseUrl': 'https://site.example'}),
      (false, {'asyncJS': null, 'searchBaseUrl': null}),
    ]) {
      expect(() => check(all, isAsync: isAsync, more: more),
          fails(contains('searchBaseUrl')));
    }
    check(all, more: {'asyncJS': null, 'searchBaseUrl': null});
  });

  group('shows', () {
    test('come as JSON or as they are', () async {
      const found = [
        {'title': 'Tom &amp; Jerry&#39;s &quot;Show&quot;', 'image': 'x', 'href': '/1'},
        // Those without a name or an address are of no use.
        {'title': '', 'href': '/2'},
        {'title': 'No address'},
        'something else',
        {'title': 5, 'href': 7},
      ];
      for (final says in [
        found,
        jsonEncode(found),
        // Some put it into JSON twice.
        jsonEncode(jsonEncode(found)),
      ]) {
        final shows = await saying('searchResults', says).find('a');
        expect(shows.map((show) => (show.id, show.title)),
            [('/1', 'Tom & Jerry\'s "Show"'), ('7', '5')]);
      }
      for (final nothing in [null, '', 'none', {}, 5]) {
        expect(await saying('searchResults', nothing).find('a'), isEmpty);
      }
    });

    test('are found by the title, or on a page of the site', () async {
      final asks = _Script({'searchResults': []});
      await client(asks).find('a b/c?');
      expect(asks.asked, ['a b/c?']);
      expect(web.asked, isEmpty);

      final reads = _Script({'searchResults': []}, isAsync: false);
      // The file may leave out which kind it is.
      for (final kind in [false, null]) {
        await client(reads, more: {'asyncJS': kind}).find('a b/c?');
        expect('${web.asked.last.address}',
            'https://site.example/search?q=a%20b%2Fc%3F');
        expect(reads.asked.last,
            'page of https://site.example/search?q=a%20b%2Fc%3F');
      }
      web.status = 403;
      await expectLater(client(reads, more: {'asyncJS': false}).find('a'),
          fails('site.example refused to answer (403)'));
    });

    test('know their year from the title or from their page', () async {
      ModuleShow named(String title) => ModuleShow(id: '1', title: title);
      expect(named('Fruits Basket (2019)').year, 2019);
      expect(named('Blade Runner 2049').year, isNull);
      Future<int?> yearIn(Object? details) =>
          saying('extractDetails', details).yearOf(show);
      expect(await yearIn([{'airdate': 'Aired: Apr 6, 2019'}]), 2019);
      expect(await yearIn({'airdate': '2019-04-06'}), 2019);
      expect(await yearIn([{'airdate': 'N/A'}]), isNull);
      expect(await yearIn([]), isNull);
      expect(await client(_Script({})).yearOf(show), isNull);
    });

    test('say when they are dubbed', () {
      for (final (title, isDub, name) in [
        ('Frieren (Dub)', true, 'Frieren'),
        ('Frieren [Dubbed]', true, 'Frieren'),
        ('Frieren (English Dub)', true, 'Frieren'),
        ('Frieren Dub', true, 'Frieren'),
        ('Frieren (Dub) (TV)', true, 'Frieren (TV)'),
        ('Frieren', false, 'Frieren'),
        ('Dublin Nights', false, 'Dublin Nights'),
      ]) {
        final show = ModuleShow(id: '1', title: title);
        expect((show.isDub, show.name), (isDub, name), reason: title);
      }
    });
  });

  group('episodes', () {
    Future<List<(int?, int)>> read(List<Map<String, Object?>> items) async => [
          for (final episode
              in await saying('extractEpisodes', items).episodesOf(show))
            (episode.season, episode.number),
        ];
    Map<String, Object?> numbered(Object? number, {Object? season}) =>
        {'href': 'e', 'number': number, 'season': ?season};

    test('have numbers, however those are written', () async {
      expect(
        await read([
          numbered(1), numbered('2'), numbered('Episode 3'), numbered(4.0), //
          // These are neither one nor the other.
          numbered(4.5), numbered('Special'), numbered(-1),
          numbered('05'),
          {'number': 6},
        ]),
        [(null, 1), (null, 2), (null, 3), (null, 4), (null, 5)],
      );
    });

    test('are counted when nobody else has', () async {
      expect(await read([numbered(null), numbered(null)]),
          [(null, 1), (null, 2)]);
      expect(await read([numbered(0), numbered(0)]), [(null, 1), (null, 2)]);
      expect(await read([numbered(1), numbered(1), numbered(1)]),
          [(null, 1), (null, 2), (null, 3)]);
      expect(await read([numbered(null)]), [(null, 1)]);
      // A single one can well be the seventh.
      expect(await read([numbered(7)]), [(null, 7)]);
    });

    test('are put in order when the newest comes first', () async {
      expect(await read([numbered(3), numbered(2), numbered(1)]),
          [(null, 1), (null, 2), (null, 3)]);
    });

    test('begin a season when the numbers start over', () async {
      expect(
        await read([
          for (final number in [1, 2, 3, 1, 2, 1]) numbered(number),
        ]),
        [(1, 1), (1, 2), (1, 3), (2, 1), (2, 2), (3, 1)],
      );
      // Some say it themselves.
      expect(
        await read([numbered(1, season: 1), numbered(2, season: '2')]),
        [(1, 1), (2, 2)],
      );
    });

    test('of a script that only reads come from the page of the show',
        () async {
      final reads = _Script({
        'extractEpisodes': [
          {'number': 1, 'href': '/1'},
        ],
        'extractStreamUrl': 'https://media.example/1.mp4',
      }, isAsync: false);
      final asked = client(reads, more: {'asyncJS': false});
      final [episode] = await asked.episodesOf(show);
      await asked.streamsOf(episode);
      expect(web.asked.map((request) => '${request.address}'),
          ['https://site.example/show', 'https://site.example/1']);
      expect(reads.asked.first, 'page of https://site.example/show');
    });
  });

  group('the video', () {
    /// The address and the name of each.
    Future<List<(String, String)>> read(Object? says) async => [
          for (final stream
              in await saying('extractStreamUrl', says).streamsOf(episode))
            ('${stream.address}', stream.name),
        ];
    const a = 'https://media.example/a.m3u8', b = 'https://media.example/b.mp4';

    test('is an address, in one of many wrappings', () async {
      for (final says in [
        a,
        ' $a\n',
        '"$a"',
        {'stream': a},
        {'streams': a},
        {'streams': [a]},
        {'stream': {'url': a}},
        {'streamUrl': a},
        {'url': a, 'subtitles': null},
        [a],
        // It was meant for the page that it stood on.
        '//media.example/a.m3u8',
        r'https:\/\/media.example\/a.m3u8',
        jsonEncode({'streams': [{'streamUrl': a, 'title': ''}]}),
      ]) {
        expect(await read(says), [(a, '')], reason: '$says');
      }
    });

    test('can be one of several', () async {
      expect(
        await read({
          'streams': [
            {'title': 'SUB &amp; 1080p', 'streamUrl': a},
            {'quality': 720, 'url': b},
            // The same once more.
            {'title': 'Again', 'streamUrl': a},
            {'title': 'Nothing', 'streamUrl': ''},
          ],
        }),
        [(a, 'SUB & 1080p'), (b, '720')],
      );
      // Or the names and the addresses in turn.
      expect(await read({'streams': ['1080p', a, '720p', b]}),
          [(a, '1080p'), (b, '720p')]);
      expect(await read({'streams': [a, b]}), [(a, ''), (b, '')]);
    });

    test('is found in what is put together in another way', () async {
      expect(
        await read({
          'sources': [{'file': a, 'label': '1080p'}],
          'subtitles': 'https://media.example/a.vtt',
          'poster': 'https://media.example/a.jpg',
        }),
        [(a, '1080p')],
      );
      expect(await read({'streams': {'sub': {'url': a}, 'dub': {'url': b}}}),
          [(a, 'sub'), (b, 'dub')]);
      expect(await read({'data': {'1080p': a, '720p': b}}),
          [(a, '1080p'), (b, '720p')]);
      final streams = await saying('extractStreamUrl', {
        'headers': {'Referer': 'https://page.example/'},
        'hls': a,
      }).streamsOf(episode);
      expect(streams.single.headers['Referer'], 'https://page.example/');
      // A sign that isn't written as it should be.
      expect(await read('https://media.example/100%.mp4?a=1&amp;b=2'),
          [('https://media.example/100%25.mp4?a=1&b=2', '')]);
    });

    test('that isn\'t there has a reason, if anybody knows it', () async {
      final script = _Script({'extractStreamUrl': '{"streams": []}'})
        ..complains = 'Error:  no player\n on the page';
      final module = client(script);
      await expectLater(module.streamsOf(episode), fails(
          'The module has found no video. It says: Error: no player on the page',
          isMissing: true));
      script.complains = null;
      await expectLater(module.streamsOf(episode),
          fails('The module has found no video for this episode'));
      // It wants to see that it is in Sora, and just finds nothing elsewhere.
      script.misses = '_0xB4F2';
      await expectLater(module.streamsOf(episode),
          fails('This module only runs in the app Sora'));
    });

    test('is only ever something in the web', () async {
      for (final says in [
        '', 'null', 'https://', 'file:///etc/passwd', //
        'magnet:?xt=1', 'javascript:alert(1)',
        {'streams': []}, {'stream': null}, {'streams': [{'title': 'a'}]},
        {'error': 'gone'}, [], null, 5,
      ]) {
        await expectLater(
            read(says), fails(contains('found no video'), isMissing: true),
            reason: '$says');
      }
    });

    test('is asked for as its site wants it', () async {
      Future<Map<String, String>> headersOf(Object? headers) async =>
          (await saying('extractStreamUrl', {
            'streams': [
              {'streamUrl': a, 'headers': headers},
            ],
          }).streamsOf(episode))
              .single
              .headers;
      const browser = {'User-Agent': ModuleSite.userAgent};
      final usual = {
        'Referer': 'https://site.example/',
        'Origin': 'https://site.example',
        ...browser,
      };
      expect(await headersOf(null), usual);
      expect(await headersOf({}), usual);
      expect(await headersOf({'Referer': 'https://a.example/'}),
          {'Referer': 'https://a.example/', ...browser});
      expect(await headersOf({'user-agent': 'Mine', 'X': 1, 'Y': null}),
          {'user-agent': 'Mine', 'X': '1'});
      // These would break the connection, or slip in a line.
      expect(await headersOf({'Host': 'b', 'range': 'bytes=0-', 'X': 'a\r\nB: c'}),
          {'X': 'aB: c', ...browser});
    });

    test('can come with subtitles', () async {
      const s = 'https://media.example/s.vtt', t = 'https://media.example/t.ass';
      Future<List<List<(String, String, String)>>> subtitlesIn(
              Object? says) async =>
          [
            for (final stream
                in await saying('extractStreamUrl', says).streamsOf(episode))
              [
                for (final subtitles in stream.subtitles)
                  ('${subtitles.address}', subtitles.label, subtitles.language),
              ],
          ];
      expect(await subtitlesIn({'stream': a, 'subtitles': s}), [
        [(s, '', '')],
      ]);
      expect(await subtitlesIn({'stream': a, 'subtitles': ''}), [isEmpty]);
      expect(
        await subtitlesIn({
          'stream': a,
          'subtitles': [
            {'url': s, 'label': 'English', 'lang': 'en'},
            {'file': t, 'language': 'de'},
          ],
        }),
        [
          [(s, 'English', 'en'), (t, 'de', 'de')],
        ],
      );
      expect(await subtitlesIn({'stream': a, 'subtitles': ['English', s, 'Deutsch', t]}), [
        [(s, 'English', ''), (t, 'Deutsch', '')],
      ]);
      // Its own come before those for all of them, each only once.
      expect(
        await subtitlesIn({
          'streams': [
            {'streamUrl': a, 'subtitle': t},
            {'streamUrl': b},
          ],
          'subtitles': [s, t],
        }),
        [
          [(t, '', ''), (s, '', '')],
          [(s, '', ''), (t, '', '')],
        ],
      );
    });

    test('is there, or it isn\'t', () async {
      final stream = ModuleStream(
          address: Uri.parse(a), headers: const {'Referer': 'https://b.example/'});
      final asked = saying('extractStreamUrl', a);
      await asked.look(stream);
      expect(web.asked.single.headers,
          {'Referer': 'https://b.example/', 'Range': 'bytes=0-0'});
      web.status = 403;
      await expectLater(asked.look(stream),
          fails('media.example doesn\'t hand out the video (403)'));
    });
  });

  group('a script that fails', () {
    test('says so itself', () async {
      await expectLater(
        saying('searchResults', const ModuleFailure('Site changed')).find('a'),
        fails('Site changed'),
      );
    });

    test('because it wants to be in Sora is told apart', () async {
      await expectLater(
        saying('extractStreamUrl',
                const ModuleFailure('Can\'t find variable: _0xB4F2'))
            .streamsOf(episode),
        fails('This module only runs in the app Sora'),
      );
    });

  });

  test('one that needs a hidden browser says so, whatever comes of it',
      () async {
    const show = ModuleShow(id: '/1', title: 'Show');
    for (final says in [null, const ModuleFailure('It is undefined')]) {
      final script = _Script({
        'searchResults': says,
        'extractEpisodes': says,
        'extractStreamUrl': says,
      });
      final module = client(script);
      script.misses = 'networkFetch';
      for (final ask in [
        () => module.find('Show'),
        () => module.episodesOf(show),
        () => module.streamsOf(episode),
      ]) {
        await expectLater(ask(), fails(contains('hidden browser')));
      }
      // Another time it may do without.
      script.misses = null;
      await expectLater(
          module.streamsOf(episode),
          fails(says?.message ?? contains('found no video')));
    }
  });

  test('what was found can be kept', () {
    const kept = ModuleShow(id: '/1', title: 'Show', firstYear: 2019);
    final again =
        ModuleShow.fromJson(jsonDecode(jsonEncode(kept.toJson())))!;
    expect((again.id, again.title, again.year), ('/1', 'Show', 2019));
    const special =
        ModuleEpisode(id: 'e', number: 3, season: 0, title: 'Beach');
    final same =
        ModuleEpisode.fromJson(jsonDecode(jsonEncode(special.toJson())))!;
    expect((same.id, same.number, same.season, same.title),
        ('e', 3, 0, 'Beach'));
    for (final other in [null, 5, {}, {'id': 1}]) {
      expect(ModuleShow.fromJson(other), isNull);
      expect(ModuleEpisode.fromJson(other), isNull);
    }
  });

  test('text from a page loses its signs', () {
    expect(ModuleClient.readable('K&ouml;ln &#8211; &#x3042; &unknown; &'),
        'K&ouml;ln – あ &unknown; &');
    expect(ModuleClient.readable('A &lt;b&gt; &hellip;'), 'A <b> …');
  });
}
