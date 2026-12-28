import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/modules/module_client.dart';
import 'package:kazumi/services/modules/module_definition.dart';
import 'package:kazumi/services/modules/module_link.dart';
import 'package:kazumi/services/modules/module_server.dart';

import 'support/fake_jellyfin.dart';

/// Jellyfin with a key instead of a password, the way the guide shows it.
Map<String, dynamic> jellyfin() => {
      'formatVersion': 2,
      'id': 'org.example.jellyfin',
      'name': 'Jellyfin Library',
      'version': '1.0.0',
      'author': 'Home Media',
      'source': {
        'defaultBaseUrl': '',
        'allowCustomBaseUrl': true,
        'timeoutSeconds': 20,
      },
      'auth': {
        'type': 'token',
        'fields': [
          {'key': 'baseUrl', 'label': 'Server address', 'required': true},
          {'key': 'api-key', 'label': 'API key', 'secret': true, 'required': true},
        ],
        'inject': {
          'location': 'header',
          'name': 'Authorization',
          'prefix': 'MediaBrowser Token=',
          'fieldKey': 'api-key',
        },
      },
      'requests': {
        'search': {
          'path': '/Items',
          'query': {
            'searchTerm': '{{query}}',
            'includeItemTypes': 'Series',
            'recursive': true,
          },
          'mapping': {
            'itemsPath': 'Items',
            'id': 'Id',
            'title': 'Name',
            'year': 'ProductionYear',
          },
        },
        'episodes': {
          'path': 'Shows/{{showId}}/Episodes',
          'mapping': {
            'itemsPath': 'Items',
            'id': 'Id',
            'title': 'Name',
            'season': 'ParentIndexNumber',
            'episode': 'IndexNumber',
          },
        },
        'stream': {
          'path': '/Items/{{episodeId}}/PlaybackInfo',
          'mapping': {
            'url': '/Videos/{{episodeId}}/stream?static=true',
            'headersPath': '',
            'subtitlesPath': 'MediaSources[0].MediaStreams',
            'subtitleUrl': 'DeliveryUrl',
            'subtitleLang': 'Language',
            'subtitleLabel': 'DisplayTitle',
          },
        },
      },
    };

/// A server that everybody uses, and that says itself where the video is.
Map<String, dynamic> archive() => {
      'formatVersion': 1,
      'id': 'org.example.archive',
      'name': 'Open collection',
      'source': {'defaultBaseUrl': 'https://archive.example.org'},
      'auth': {'type': 'none'},
      'requests': {
        'search': {
          'path': '/search',
          'query': {'q': 'title:({{query}}) AND year:{{ year }}'},
          'mapping': {'itemsPath': '@self', 'id': 'id', 'title': 'title'},
        },
        'episodes': {
          'path': '/list/{{showId}}',
          'mapping': {'id': 'id', 'episode': 'name'},
        },
        'stream': {
          'path': '/play/{{episodeId}}',
          'mapping': {'url': 'files[0].url'},
        },
      },
    };

Future<ModuleDefinition> read(Object? json) async =>
    switch (await ModuleLink.read(utf8.encode(jsonEncode(json)))) {
      FoundModule(:final module) => module,
      _ => fail('This is a list'),
    };

Future<String> problemOf(Object? json) async {
  try {
    await read(json);
  } on ModuleFailure catch (failure) {
    return failure.message;
  }
  fail('Nothing is wrong with it');
}

void main() {
  ModuleClient clientOf(ModuleDefinition module, ModuleServer server,
          [Map<String, String> account = const {}]) =>
      ModuleClient(module, server: server, device: 'phone', account: account);

  test('reads who made it, and what it asks for', () async {
    final module = await read(jellyfin());
    expect(module.name, 'Jellyfin Library');
    expect(module.host, isNull);
    expect(module.server, 'The server you enter');
    expect(module.timeout, const Duration(seconds: 20));
    expect(
        module.fields
            .map((field) => (field.key, field.type, field.isRequired)),
        [
          ('baseUrl', SignInFieldType.url, true),
          ('api_key', SignInFieldType.token, true),
        ]);

    final open = await read(archive());
    expect(open.host, 'archive.example.org');
    expect((open.version, open.author), ('1.0', 'Unknown'));
    expect(open.needsSignIn, isFalse);
    expect(open.timeout, isNull);
  });

  test('reads the example of the guide', () async {
    final guide = File('docs/MODULES.md').readAsStringSync();
    final example = RegExp(r'## The second format.*?```json\n(.*?)```',
            dotAll: true)
        .firstMatch(guide)!
        .group(1)!;
    final module = await read(jsonDecode(example));
    expect(module.name, 'My Jellyfin');
    expect(module.headers, {'Authorization': 'MediaBrowser Token={token}'});
    expect(module.play.address, '/Videos/{episode.id}/stream?static=true');
  });

  test('is kept as a module of the first format', () async {
    final module = await read(jellyfin());
    final again =
        ModuleDefinition.read(jsonDecode(jsonEncode(module.json)));
    expect(again.play.address, module.play.address);
    expect(again.timeout, module.timeout);
  });

  test('plays from the server that was entered', () async {
    final library = JellyfinLibrary();
    final server = LibraryServer(library..token = 'key');
    final module = await read(jellyfin());
    final account = await clientOf(module, server)
        .signIn({'baseUrl': '192.168.1.20:8096', 'api_key': 'key'});
    expect(account, {'baseUrl': 'http://192.168.1.20:8096', 'api_key': 'key'});

    final client = clientOf(module, server, account);
    final show = (await client.find('frieren')).single;
    expect((show.title, show.year), ('Frieren: Beyond Journey\'s End', 2023));
    final episodes = await client.episodesOf(show);
    expect(episodes.map((episode) => (episode.season, episode.number)),
        [(0, 1), (1, 1), (1, 2), (1, 3), (1, 4)]);
    final video = await client.play(show, episodes[1]);
    expect('${video.address}',
        'http://192.168.1.20:8096/Videos/e1/stream?static=true');
    expect(video.headers, {'Authorization': 'MediaBrowser Token=key'});
    // The one that is there has no address of its own.
    expect(video.subtitles, isEmpty);
  });

  test('finds the video when a module only knows where the file is', () async {
    final json = jellyfin();
    json['requests']['stream']['mapping']['url'] = 'MediaSources[0].Path';
    expect((await read(json)).play.address,
        '/Videos/{episode.id}/stream?static=true');
  });

  test('an address can be given, or be the only one', () async {
    final json = jellyfin();
    json['source']['defaultBaseUrl'] = 'https://media.example.org';
    final field = (await read(json)).fields.first;
    expect((field.type, field.initial),
        (SignInFieldType.url, 'https://media.example.org'));
    expect((await read(json)).server,
        'media.example.org, or the server you enter');

    json['source']['allowCustomBaseUrl'] = false;
    final module = await read(json);
    expect(module.host, 'media.example.org');
    expect(module.fields.map((field) => field.key), ['api_key']);

    // Nobody said where the server is, so people have to.
    final nowhere = archive()..remove('source');
    expect((await read(nowhere)).fields.single.label, 'Server address');
  });

  test('a key can go into the address of each request', () async {
    final json = jellyfin();
    json['auth']['inject'] = {
      'location': 'query',
      'name': 'api_key',
      'fieldKey': 'api-key',
    };
    final module = await read(json);
    expect(module.headers, isEmpty);
    for (final request in [
      module.find.request,
      module.episodes!.request,
      module.play.request!,
    ]) {
      expect(request.query['api_key'], '{api_key}');
    }
  });

  test('the server can say where the video is', () async {
    final module = await read(archive());
    final asked = <Uri>[];
    final server = _Answers((address) {
      asked.add(address);
      return switch (address.pathSegments.first) {
        'search' => [
            {'id': 'a', 'title': 'Akira'},
          ],
        'list' => [
            {'id': 'x', 'name': 'Akira - 02.mkv'},
          ],
        _ => {
            'files': [
              {'url': 'https://videos.example.org/akira.mp4'},
            ],
          },
      };
    });
    final client = clientOf(module, server);
    final show = (await client.find('Akira', year: 1988)).single;
    final episode = (await client.episodesOf(show)).single;
    expect(episode.number, 2);
    final video = await client.play(show, episode);
    expect('${video.address}', 'https://videos.example.org/akira.mp4');
    expect(asked.map((address) => address.path),
        ['/search', '/list/a', '/play/x']);
    expect(asked.first.queryParameters, {'q': 'title:(Akira) AND year:1988'});
  });

  test('says what is wrong with a file', () async {
    expect(await problemOf(jellyfin()..['formatVersion'] = 3),
        contains('newer version of Starumi'));
    expect(await problemOf(jellyfin()..remove('id')), contains('"id"'));
    final noAddress = jellyfin();
    noAddress['requests']['stream']['mapping'].remove('url');
    expect(await problemOf(noAddress), contains('mapping.url'));
    final wrongName = jellyfin();
    wrongName['requests']['episodes']['path'] = '/Shows/{{shwoId}}';
    expect(await problemOf(wrongName),
        '{shwoId} in "requests.episodes" stands for nothing');
    // The modules of other apps are something else.
    expect(
        await problemOf({
          'sourceName': 'Something',
          'scriptUrl': 'https://example.org/module.js',
        }),
        'This isn\'t a module for Starumi');
  });

  test('reads a list that doesn\'t say what it is', () async {
    final found = await ModuleLink.read(
      utf8.encode(jsonEncode({
        'name': 'My modules',
        'modules': [
          {'id': 'a', 'name': 'A', 'url': 'https://example.org/a.json'},
          {'id': 'b', 'name': 'B', 'url': 'b.json'},
          {'id': 'c', 'name': 'Without an address'},
        ],
      })),
      address: Uri.parse('https://example.net/lists/all.json'),
    );
    final list = (found as FoundRepository).repository;
    expect(list.name, 'My modules');
    expect(list.modules.map((entry) => '${entry.address}'),
        ['https://example.org/a.json', 'https://example.net/lists/b.json']);
  });
}

class _Answers extends ModuleServer {
  _Answers(this.answer);

  final Object? Function(Uri address) answer;

  @override
  ModuleServer of(Map<String, String> account,
          {Duration? timeout, bool isSigningIn = false}) =>
      this;

  @override
  Future<Object?> ask(Uri address,
          {String method = 'GET',
          Map<String, String> headers = const {},
          Object? body,
          Map<String, String>? form}) async =>
      answer(address);

  @override
  Future<({Uri address, Map<String, String> headers})> locate(Uri address,
      {Map<String, String> headers = const {}}) async {
    expect(headers, isEmpty);
    return (address: address, headers: headers);
  }
}
