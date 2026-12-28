import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/modules/module_error.dart';
import 'package:kazumi/services/modules/module_http_client.dart';
import 'package:kazumi/services/modules/module_models.dart';
import 'package:kazumi/services/modules/repo_loader.dart';

import '../support/fake_modules.dart';

void main() {
  Matcher fails(String code) => throwsA(isA<ModuleException>()
      .having((failure) => failure.code, 'code', code));

  /// The example for Jellyfin with one thing changed.
  StarumiModule changed(void Function(dynamic module) change) {
    final file = exampleFile('jellyfin');
    change(file);
    return RepoLoader().parseModuleJson(file);
  }

  test('reads the examples of the guide', () {
    for (final name in ['jellyfin', 'emby']) {
      final module = exampleModule(name);
      expect(module.id, name);
      expect(module.askedFields.map((field) => (field.key, field.secret)),
          [('baseUrl', false), ('token', true)]);
      expect(module.askedFields.last.help, contains('API Keys'));
    }
    final list = RepoLoader().parse(exampleFile('repository'),
        url: 'https://example.com/modules/repository.json')
        as ModuleRepositoryManifest;
    expect(list.modules.map((entry) => entry.url), [
      'https://example.com/modules/jellyfin.json',
      'https://example.com/modules/emby.json',
    ]);
  });

  test('reads a module again the way it was kept', () {
    final module = exampleModule('jellyfin', sourceUrl: 'https://a.example/b');
    final again = StarumiModule.fromJson(module.toJson());
    expect(again.toJson(), module.toJson());
    expect(again.sourceUrl, 'https://a.example/b');
    expect(again.askedFields.last.help, isNotEmpty);
  });

  test('says when a file isn\'t what it should be', () {
    expect(() => changed((module) => module['format'] = 'starumi.module'),
        fails('unsupported_format'));
    expect(() => changed((module) => module['formatVersion'] = 3),
        fails('unsupported_format'));
    for (final (name, change) in <(String, void Function(dynamic))>[
      ('formatVersion', (module) => module.remove('formatVersion')),
      ('name', (module) => module.remove('name')),
      ('id', (module) => module['id'] = {}),
      ('requests', (module) => module['requests'] = 5),
      ('requests.stream', (module) => module['requests'].remove('stream')),
      (
        'requests.search.mapping.title',
        (module) => module['requests']['search']['mapping'].remove('title')
      ),
      (
        'requests.episodes.mapping',
        (module) => module['requests']['episodes']['mapping'] = 'Items'
      ),
      (
        'requests.stream.mapping.url',
        (module) => module['requests']['stream']['mapping']['url'] = ' '
      ),
    ]) {
      expect(
        () => changed(change),
        throwsA(isA<ModuleException>()
            .having((failure) => failure.code, 'code', 'missing_fields')
            .having((failure) => failure.message, 'message',
                'The module is missing “$name”.')),
      );
    }
    expect(() => changed((module) => module['auth'] = 'token'),
        fails('invalid_json'));
    expect(
      () => changed((module) =>
          module['source']['defaultBaseUrl'] = 'http://library.example'),
      fails('insecure_url'),
    );
  });

  test('says when a file is for another app, or no module at all', () async {
    Future<Object> read(String text) =>
        RepoLoader().read(const Utf8Encoder().convert(text));
    for (final text in [
      '{"name": "Else", "version": "1.0", "script": "https://a.example/a.js"}',
      '[{"id": "a", "name": "A"}]',
      '{}',
    ]) {
      await expectLater(read(text), fails('not_a_module'));
    }
    await expectLater(
        read('{"name": "Else", "modules": [{"name": "A", "script": "a.js"}]}'),
        fails('no_list'));
    for (final text in ['<html></html>', '{"formatVersion": 2,}', '']) {
      await expectLater(read(text), fails('invalid_json'));
    }
    expect(await read('{"modules": []}'), isA<ModuleRepositoryManifest>());
  });

  test('reads what people write by hand', () {
    final module = changed((module) => module
      ..['id'] = 5
      ..['version'] = 1.2
      ..['author'] = null
      ..['source'] = {
        'defaultBaseUrl': '[https://a.example](https://a.example)',
        'timeoutSeconds': '30',
      });
    expect(module.id, '5');
    expect(module.version, '1.2');
    expect(module.author, 'Unknown');
    expect(module.source.defaultBaseUrl, 'https://a.example');
    expect(module.source.timeoutSeconds, 30);
  });

  test('asks for the address of the server when nobody else knows it', () {
    List<(String, bool)> asked(Object? source, List<Object> fields) =>
        changed((module) => module
              ..['source'] = source
              ..['auth'] = {'fields': fields})
            .askedFields
            .map((field) => (field.label, field.required))
            .toList();
    const optional = {'key': 'baseUrl', 'label': 'Where'};
    const known = {'defaultBaseUrl': 'https://library.example'};
    expect(asked(null, []), [('Server address', true)]);
    expect(asked(null, [optional]), [('Where', true)]);
    expect(asked(known, []), isEmpty);
    expect(asked(known, [optional]), [('Where', false)]);
    expect(asked({...known, 'allowCustomBaseUrl': false}, [optional]), isEmpty);
    // A field without a name is called by its key.
    expect(asked(known, [{'key': 'user'}]), [('user', false)]);
  });

  test('leaves out what a list has wrong', () {
    final list = RepoLoader().parse({
      'name': 'Mine',
      'modules': [
        {'id': 'a', 'name': 'A', 'url': 'a.json'},
        {'id': 'b', 'name': 'B'},
        {'id': 'c', 'url': 'c.json'},
        {'id': 'd', 'name': 'D', 'url': 'http://d.example/d.json'},
        {'id': 'e', 'name': 'E', 'url': 'https://[e.example/e.json'},
        {
          'id': 'f',
          'name': 'F',
          'version': 2,
          'url': '[https://f.example/f.json](https://f.example/f.json)',
        },
        5,
      ],
    }, url: 'https://example.com/list.json') as ModuleRepositoryManifest;
    expect(list.modules.map((entry) => entry.url),
        ['https://example.com/a.json', 'https://f.example/f.json']);
    expect(list.modules.last.version, '2');
    expect(list.author, 'Unknown');
    // In a file, only whole addresses lead anywhere.
    final file = RepoLoader().parse({
      'modules': [
        {'id': 'a', 'name': 'A', 'url': 'a.json'},
        {'id': 'b', 'name': 'B', 'url': 'https://b.example/b.json'},
      ],
    }) as ModuleRepositoryManifest;
    expect(file.modules.single.id, 'b');
  });

  test('takes the page of a file on GitHub for the file', () {
    const raw = 'https://raw.githubusercontent.com/a/b/main/c/d.json';
    for (final way in ['blob', 'raw']) {
      expect(RepoLoader.fileOf('https://github.com/a/b/$way/main/c/d.json'),
          raw);
    }
    expect(RepoLoader.fileOf(' $raw '), raw);
    expect(RepoLoader.fileOf('https://github.com/a/b'), 'https://github.com/a/b');
  });

  test('knows which version is newer', () {
    expect(RepoLoader.isNewer('1.10', '1.9'), isTrue);
    expect(RepoLoader.isNewer('2', '1.9.9'), isTrue);
    expect(RepoLoader.isNewer('1.0.1', '1'), isTrue);
    expect(RepoLoader.isNewer('1.0', '1'), isFalse);
    expect(RepoLoader.isNewer('1.0-beta', '1.0'), isFalse);
    expect(RepoLoader.isNewer('1.8', '1.9'), isFalse);
  });

  group('an address', () {
    test('is read the way people type it', () {
      String read(String text) => ModuleHttpClient.serverAddress(text);
      expect(read(' 192.168.1.5:8096 '), 'http://192.168.1.5:8096');
      expect(read('nas.local:8096/'), 'http://nas.local:8096');
      expect(read('jellyfin.example.com'), 'https://jellyfin.example.com');
      expect(read('http://jellyfin.example.com:8096'),
          'https://jellyfin.example.com:8096');
      expect(read('https://192.168.1.5'), 'https://192.168.1.5');
      expect(read('https://a.example/media/web/index.html?a#!/b'),
          'https://a.example/media');
      for (final text in ['', 'two words', 'ftp://nas.local', 'https://']) {
        expect(() => read(text), fails('invalid_url'), reason: text);
      }
    });

    test('belongs to a home network or not', () {
      for (final host in [
        '10.0.0.1', '172.16.0.1', '172.31.255.1', '192.168.0.1', //
        '127.0.0.1', '::1', 'localhost', 'nas.local', 'nas.lan', 'nas.home',
      ]) {
        expect(ModuleHttpClient.isHomeNetworkHost(host), isTrue, reason: host);
      }
      for (final host in [
        '172.32.0.1', '192.169.0.1', '1.1.1.1', '10.0.0', '10.0.0.256', //
        'example.com', '10.0.0.1.example.com', 'local',
      ]) {
        expect(ModuleHttpClient.isHomeNetworkHost(host), isFalse, reason: host);
      }
    });
  });
}
