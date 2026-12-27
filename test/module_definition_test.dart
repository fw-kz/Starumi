import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/modules/module_definition.dart';
import 'package:kazumi/services/modules/module_link.dart';
import 'package:kazumi/services/modules/module_server.dart';

/// One of the examples in the guide.
Map<String, dynamic> example(String name) =>
    jsonDecode(File('docs/modules/$name.json').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  String? problemOf(Object? json) {
    try {
      ModuleDefinition.read(json);
      return null;
    } on ModuleFormatException catch (e) {
      return e.message;
    }
  }

  /// The example for Jellyfin with one thing changed.
  Map<String, dynamic> changed(void Function(dynamic module) change) {
    final module = example('jellyfin');
    change(module);
    return module;
  }

  test('reads the examples of the guide', () {
    final jellyfin = ModuleDefinition.read(example('jellyfin'));
    expect(jellyfin.name, 'Jellyfin');
    expect(jellyfin.fields.map((field) => field.type), [
      SignInFieldType.url,
      SignInFieldType.text,
      SignInFieldType.password,
    ]);
    expect(jellyfin.fields.last.isRequired, isFalse);
    expect(jellyfin.forSignInOnly, {'password'});
    expect(ModuleDefinition.read(example('folder')).signIn, isNull);
  });

  test('says what is wrong with a file', () {
    expect(problemOf([]), 'This isn\'t a module for Starumi');
    expect(problemOf({'format': 'something else'}),
        'This isn\'t a module for Starumi');
    expect(problemOf(changed((module) => module['formatVersion'] = 2)),
        contains('newer version of Starumi'));
    expect(problemOf(changed((module) => module.remove('name'))),
        contains('"name"'));
    expect(problemOf(changed((module) => module['id'] = 'a/b')),
        contains('"id"'));
    expect(
      problemOf(changed(
          (module) => module['requests']['find']['path'] = 'https://a.com/')),
      contains('requests.find'),
    );
    expect(
      problemOf(changed(
          (module) => module['requests']['find']['fields'].remove('title'))),
      contains('"title"'),
    );
    expect(
      problemOf(changed(
          (module) => module['requests']['find']['method'] = 'DELETE')),
      contains('DELETE'),
    );
    expect(problemOf(changed((module) => module['requests'] = 5)),
        contains('requests'));
  });

  test('finds names that stand for nothing', () {
    expect(
      problemOf(changed((module) =>
          module['requests']['episodes']['path'] = '/Shows/{shwo.id}')),
      '{shwo.id} in "requests.episodes" stands for nothing',
    );
    // The episode isn't known yet when they are listed.
    expect(
      problemOf(changed((module) =>
          module['requests']['episodes']['path'] = '/Shows/{episode.id}')),
      isNotNull,
    );
  });

  test('can\'t decide for people whether a server is to be trusted', () {
    expect(
      problemOf(changed((module) =>
          module['signIn']['request']['keep']['*trust'] = 'ServerId')),
      contains('unlike "*trust"'),
    );
    expect(
      problemOf(changed(
          (module) => module['signIn']['fields'][0]['key'] = '*trust')),
      contains('unlike "*trust"'),
    );
  });

  test('a password is for the sign-in only', () {
    expect(
      problemOf(changed((module) => module['headers']['X'] = '{password}')),
      '{password} can only be used in "signIn.request"',
    );
  });

  test('takes values from an answer', () {
    final module = ModuleDefinition.read(changed((module) {
      module['requests']['find']['fields'] = {
        'id': 'Id',
        'title': ['Names[0].Text', 'Name'],
        'year': r'Dates.Year',
      };
    }));
    final fields = module.find.fields;
    final item = {
      'Id': 7,
      'Name': ' Show ',
      'Names': [
        {'Text': ''},
      ],
      'Dates': null,
    };
    expect(fields['id']!.textOf(item), '7');
    expect(fields['title']!.textOf(item), 'Show');
    expect(fields['year']!.textOf(item), '');
    expect(fields['title']!.textOf('something else'), '');
  });

  test('conditions know several values and stars', () {
    final videos =
        ModuleDefinition.read(example('folder')).episodes!.where!;
    expect(videos.isMetBy({'name': 'Show 1.MKV'}), isTrue);
    expect(videos.isMetBy({'name': 'Show 1.srt'}), isFalse);
    expect(videos.isMetBy({'other': 'Show 1.mkv'}), isFalse);
    final folders = ModuleDefinition.read(example('folder')).find.where!;
    expect(folders.isMetBy({'is_dir': true}), isTrue);
    expect(folders.isMetBy({'is_dir': false}), isFalse);
  });

  test('fills in names, also in the body of a request', () {
    expect(fillIn('a {b} {c} {}', {'b': '1'}), 'a 1  {}');
    expect(
      fillInBody({
        'name': '{b}',
        'more': ['x{b}', 5],
      }, {'b': '1'}),
      {
        'name': '1',
        'more': ['x1', 5],
      },
    );
  });

  test('compares versions by their numbers', () {
    expect(isNewerVersion('1.10', '1.9'), isTrue);
    expect(isNewerVersion('2', '1.9.9'), isTrue);
    expect(isNewerVersion('1.0', '1'), isFalse);
    expect(isNewerVersion('1.0', '1.0.1'), isFalse);
  });

  group('a list of modules', () {
    final address = Uri.parse('https://example.com/modules/list.json');

    test('has the files beside it', () {
      final list =
          ModuleRepository.read(example('repository'), address: address);
      expect(list.name, 'Starumi examples');
      expect(list.modules.map((entry) => '${entry.address}'), [
        'https://example.com/modules/jellyfin.json',
        'https://example.com/modules/emby.json',
        'https://example.com/modules/folder.json',
      ]);
      // What the list says is what the files say.
      for (final entry in list.modules) {
        final module = ModuleDefinition.read(example(entry.id));
        expect((module.id, module.name, module.version, module.description),
            (entry.id, entry.name, entry.version, entry.description));
      }
    });

    test('is still of use when one entry is wrong', () {
      final list = ModuleRepository.read({
        ...example('repository'),
        'modules': [
          {'id': 'a', 'name': 'A', 'url': 'https://other.com/a.json'},
          {'id': 'b'},
        ],
      }, address: address);
      expect(list.modules.single.name, 'A');
    });
  });

  group('a link', () {
    List<int> bytes(Object? json) => utf8.encode(jsonEncode(json));

    test('leads to a module or to a list of them', () async {
      final address = Uri.parse('https://example.com/list.json');
      expect(await ModuleLink.read(bytes(example('jellyfin'))),
          isA<FoundModule>());
      expect(
        await ModuleLink.read(bytes(example('repository')), address: address),
        isA<FoundRepository>(),
      );
      // Without an address nobody knows where its modules are.
      await expectLater(ModuleLink.read(bytes(example('repository'))),
          throwsA(isA<ModuleFailure>()));
      await expectLater(
        ModuleLink.read(utf8.encode('<html>'), address: address),
        throwsA(isA<ModuleFailure>().having((failure) => failure.message,
            'message', 'There is no module at this address')),
      );
    });

    test('to a page of GitHub leads to the file it shows', () {
      expect(
        '${ModuleLink.fileOf(Uri.parse('https://github.com/a/b/blob/main/docs/my%20module.json?x#L1'))}',
        'https://raw.githubusercontent.com/a/b/main/docs/my%20module.json',
      );
      for (final other in [
        'https://github.com/a/b',
        'https://example.com/a/b/blob/main/c.json',
      ]) {
        expect('${ModuleLink.fileOf(Uri.parse(other))}', other);
      }
    });
  });
}
