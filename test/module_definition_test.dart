import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/modules/module_definition.dart';
import 'package:kazumi/services/modules/module_failure.dart';
import 'package:kazumi/services/modules/module_link.dart';

import 'support/fake_modules.dart';

/// One of the examples in the guide.
Map<String, dynamic> example(String name) =>
    jsonDecode(File('docs/modules/$name.json').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  final address = Uri.parse('https://example.com/modules/a.json');

  ModuleDefinition read(Map<String, Object?> change) =>
      ModuleDefinition.read(moduleFile('Name', more: change), address: address);

  group('the file of a module', () {
    test('says what it is', () {
      final module = read({
        'iconUrl': 'https://example.com/icon.png',
        'version': 1.2,
        'scriptUrl': 'https://example.com/a.js',
      });
      expect(
        (module.name, module.author, module.version, module.language),
        ('Name', 'Somebody', '1.2', 'English (SUB)'),
      );
      expect((module.icon, module.quality),
          ('https://example.com/icon.png', '1080p'));
      expect('${module.site}', 'https://site.example/');
      expect('${module.script}', 'https://example.com/a.js');
      expect(module.searchPage, 'https://site.example/search?q=%s');
      expect(module.fetchesItself, isTrue);
      expect(module.id, '$address');
    });

    test('is written in more than one way', () {
      final module = read({
        'author': 'Me',
        'iconUrl': null,
        'iconURL': 'https://example.com/b.png',
        'scriptUrl': null,
        'scriptURL': '../b.js',
        'baseUrl': 'site.example',
        'asyncJS': null,
      });
      expect((module.author, module.icon),
          ('Me', 'https://example.com/b.png'));
      // Beside the file of the module.
      expect('${module.script}', 'https://example.com/b.js');
      expect('${module.site}', 'https://site.example');
      expect(module.fetchesItself, isNull);
      expect(read({'baseUrl': null}).site, isNull);
      expect(read({'baseUrl': 'file:///a'}).site, isNull);
      expect(
          '${read({'scriptUrl': 'https://github.com/a/b/blob/main/c.js'}).script}',
          'https://raw.githubusercontent.com/a/b/main/c.js');
    });

    test('says what is wrong with it', () {
      String? problemOf(Object? json) {
        try {
          ModuleDefinition.read(json, address: address);
          return null;
        } on ModuleFormatException catch (e) {
          return e.message;
        }
      }

      Object? changed(Map<String, Object?> change) =>
          moduleFile('Name', more: change);
      expect(problemOf(changed({})), isNull);
      for (final other in [null, [], 'text', {}, {'name': 'other'}]) {
        expect(problemOf(other), 'This isn\'t a module for Starumi');
      }
      expect(problemOf(changed({'sourceName': ''})), contains('sourceName'));
      expect(problemOf(changed({'scriptUrl': null})), contains('scriptUrl'));
      expect(problemOf(changed({'scriptUrl': 'file:///a.js'})),
          contains('isn\'t the address of a script'));
      // Both formats of 0.8.3 have these.
      expect(problemOf({'name': 'Jellyfin', 'requests': {}}),
          contains('made for Starumi 0.8.3'));
      for (final reading in [
        {'type': 'manga'},
        {'type': 'Novels'},
        {'novel': true},
      ]) {
        expect(problemOf(changed(reading)), contains('only plays videos'));
      }
      expect(problemOf(changed({'type': 'anime'})), isNull);
    });
  });

  test('compares versions by their numbers', () {
    expect(isNewerVersion('1.10', '1.9'), isTrue);
    expect(isNewerVersion('2', '1.9.9'), isTrue);
    expect(isNewerVersion('1.0', '1'), isFalse);
    expect(isNewerVersion('1.0', '1.0.1'), isFalse);
    expect(isNewerVersion('', '1'), isFalse);
  });

  group('a list of modules', () {
    final address = Uri.parse('https://example.com/modules/list.json');
    List<(String, String)> read(Object? json) => [
          for (final entry
              in ModuleRepository.read(json, address: address).modules)
            ('${entry.address}', entry.name),
        ];

    test('has the files beside it', () {
      final list =
          ModuleRepository.read(example('repository'), address: address);
      expect((list.name, list.author), ('Starumi examples', 'Starumi'));
      for (final entry in list.modules) {
        final file = entry.address.pathSegments.last;
        expect('${entry.address}', 'https://example.com/modules/$file');
        // What the list says is what the files say.
        expect(ModuleDefinition.read(jsonDecode(
                File('docs/modules/$file').readAsStringSync()),
                address: entry.address).name, entry.name);
      }
    });

    test('is written in more than one way', () {
      const entries = [
        {'name': 'A', 'manifestUrl': 'https://a.example/a.json'},
        {'sourceName': 'B', 'metadataUrl': 'b.json'},
        'https://github.com/a/b/blob/main/modules/c%20d.json',
        // One that is wrong doesn't take the others away.
        {'name': 'Nothing'},
        5,
        // The same once more.
        {'name': 'Again', 'url': 'b.json'},
      ];
      for (final json in [
        entries,
        {'modules': entries},
        {'sources': entries},
      ]) {
        expect(ModuleRepository.isOne(json), isTrue);
        expect(read(json), [
          ('https://a.example/a.json', 'A'),
          ('https://example.com/modules/b.json', 'B'),
          (
            'https://raw.githubusercontent.com/a/b/main/modules/c%20d.json',
            'c d'
          ),
        ]);
      }
      expect(ModuleRepository.read(entries, address: address).name,
          'example.com');
      expect(ModuleRepository.isOne(moduleFile('A')), isFalse);
    });
  });

  group('an address', () {
    test('can be inside the link of another app', () {
      const inside = 'https://example.com/a.json';
      expect(
          ModuleAddress.within('sora://module?url=https%3A%2F%2Fexample.com%2Fa.json'),
          inside);
      expect(ModuleAddress.within('shirox://module?url=$inside'), inside);
      for (final plain in [inside, 'example.com/a.json', 'what', '']) {
        expect(ModuleAddress.within(plain), plain);
      }
    });

    test('of a page of GitHub leads to the file it shows', () {
      expect(
        '${ModuleAddress.ofFile(Uri.parse('https://github.com/a/b/blob/main/docs/my%20module.json?x#L1'))}',
        'https://raw.githubusercontent.com/a/b/main/docs/my%20module.json',
      );
      for (final other in [
        'https://github.com/a/b',
        'https://example.com/a/b/blob/main/c.json',
      ]) {
        expect('${ModuleAddress.ofFile(Uri.parse(other))}', other);
      }
    });
  });

  group('a link', () {
    late FakeServer server;
    late ModuleLink link;
    setUp(() => link = ModuleLink(server = FakeServer()));

    Matcher fails(String message) => throwsA(isA<ModuleFailure>()
        .having((failure) => failure.message, 'message', contains(message)));
    Uri at(String name) => Uri.parse('https://example.com/$name');

    test('leads to a module with its script, or to a list', () async {
      server
        ..add(moduleFile('a'))
        ..files['https://example.com/list.json'] = example('repository');
      final found = await link.open(at('a.json')) as FoundModule;
      expect((found.module.name, found.script), ('a', 'a'));
      final list = await link.open(at('list.json')) as FoundRepository;
      expect(list.repository.modules, hasLength(2));
      // The script of one that nobody wants isn't fetched.
      server.files.remove('https://example.com/a.js');
      expect(await link.openIf(at('a.json'), (module) => false), isNull);
      await expectLater(link.open(at('a.json')), fails('its script has gone'));
    });

    test('to something else says what that is', () async {
      server.files
        ..['https://example.com/page'] = '<html>'
        ..['https://example.com/a.js'] = 'async function searchResults() {}'
        ..['https://example.com/b'] = 'nothing'
        ..['https://example.com/c.json'] = moduleFile('page')
        ..['https://example.com/page.js'] = ' <!DOCTYPE html>'
        // With a mark that some programs put at the beginning.
        ..['https://example.com/d.json'] = '\uFEFF${jsonEncode(moduleFile('b'))}'
        ..['https://example.com/b.js'] = 'b';
      await expectLater(link.open(at('gone')), fails('There is nothing'));
      await expectLater(link.open(at('page')), fails('This is a web page'));
      await expectLater(link.open(at('a.js')), fails('This is the script'));
      await expectLater(link.open(at('b')), fails('This isn\'t a module'));
      await expectLater(link.open(at('c.json')), fails('leads to a web page'));
      expect(await link.open(at('d.json')), isA<FoundModule>());
    });

    test('isn\'t needed for files that are here', () async {
      List<int> bytes(Object? json) => utf8.encode(jsonEncode(json));
      final script = utf8.encode('the script');
      final found = await link
          .read({'a.json': bytes(moduleFile('a')), 'A.JS': script});
      expect((found.script, found.module.id), ('the script', 'file a'));
      // The script can still be somewhere else.
      server.files['https://example.com/far.js'] = 'far';
      expect(
        (await link.read({
          'a.json': bytes(moduleFile('a',
              more: {'scriptUrl': 'https://example.com/far.js'})),
        }))
            .script,
        'far',
      );
      await expectLater(link.read({'a.json': bytes(moduleFile('a'))}),
          fails('Choose “a.js” together with it'));
      await expectLater(link.read({'a.js': script}),
          fails('Choose its .json file together with it'));
      await expectLater(
          link.read({
            'a.json': bytes(moduleFile('a')),
            'b.json': bytes(moduleFile('b')),
          }),
          fails('one module at a time'));
      await expectLater(link.read({'list.json': bytes(example('repository'))}),
          fails('Add it with its link'));
    });
  });
}
