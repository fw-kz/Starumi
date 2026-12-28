import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/services/modules/module_client.dart';
import 'package:kazumi/services/modules/module_definition.dart';
import 'package:kazumi/services/modules/module_failure.dart';
import 'package:kazumi/services/modules/module_link.dart';

import 'support/fake_modules.dart';

BangumiItem show(int id, String title,
        {String airDate = '', String format = 'TV'}) =>
    BangumiItem(
      id: id,
      type: 2,
      name: title,
      nameCn: title,
      summary: '',
      airDate: airDate,
      airWeekday: 0,
      rank: 0,
      images: {'format': format},
      tags: [],
      alias: [],
      ratingScore: 0,
      votes: 0,
      votesCount: [],
      info: '',
    );

/// Finds shows, but has a bad day when it comes to their episodes.
class _Broken extends FakeSite {
  bool isBroken = false;

  @override
  Future<Object?> answer(String function, String word) =>
      isBroken && function == 'extractEpisodes'
          ? throw const ModuleFailure('Too busy')
          : super.answer(function, word);
}

void main() {
  /// What the modules "one" and "two" are about.
  late FakeSite one;
  late FakeSite two;
  late FakeServer server;
  late FakeStore store;
  late ModulesController modules;
  final frieren = show(1, 'Frieren: Beyond Journey\'s End');

  /// The app after a start.
  Future<ModulesController> start({Duration rest = Duration.zero}) async {
    final modules = ModulesController(
      store: store,
      server: server,
      startScript: FakeSites({'one': one, 'two': two}).start,
      rest: rest,
      detailsOf: (id, {total}) async => const [],
    );
    await modules.init();
    return modules;
  }

  Future<AddedModule> add(String name) async {
    final found = foundModule(name);
    await modules.add(found);
    return modules.moduleWith(found.module.id)!;
  }

  List<int> playable(int showId) =>
      modules.sourceOf(showId)?.listing.episodes.keys.toList() ?? const [];

  Matcher fails(Object message) => throwsA(isA<ModuleFailure>()
      .having((failure) => failure.message, 'message', message));

  setUp(() async {
    one = FakeSite();
    two = FakeSite();
    server = FakeServer();
    store = FakeStore();
    modules = await start();
  });

  group('the list of modules', () {
    test('is kept, with their scripts', () async {
      await add('one');
      modules = await start();
      final module = modules.modules.single;
      expect((module.name, module.script, module.isOn), ('one', 'one', true));
      expect('${module.link}', 'https://example.com/one.json');
      // One from a file has no link, and its script is beside it.
      final file = await modules.read({
        'two.json': utf8.encode(jsonEncode(moduleFile('two'))),
        'two.js': utf8.encode('two'),
      });
      await modules.add(file);
      modules = await start();
      expect(modules.modules.map((module) => module.name), ['one', 'two']);
      expect(modules.modules.last.link, isNull);
      expect((await modules.search(frieren)).source, isNotNull);
    });

    test('leaves out what can\'t be read any more', () async {
      await add('one');
      final state = jsonDecode(store.text!) as Map<String, dynamic>;
      (state['modules'] as List)
        ..add({'file': {'format': 'other'}})
        // The script of this one has gone.
        ..add({'file': moduleFile('two'), 'link': 'https://example.com/two.json'});
      state['choices'] = [
        {'id': 'x'},
        5,
      ];
      store.text = jsonEncode(state);
      expect((await start()).modules, hasLength(1));
      store.text = 'nonsense';
      expect((await start()).modules, isEmpty);
    });

    test('has each of them once', () async {
      await add('one');
      await add('two');
      await modules.add(foundModule('one', version: '2.0'));
      expect(
        modules.modules.map((module) => (module.name, module.definition.version)),
        [('one', '2.0'), ('two', '1.0')],
      );
    });

    test('loses everything of a module with it', () async {
      final module = await add('one');
      await modules.choose(
          frieren, module, const ModuleShow(id: 's1', title: 'Frieren'));
      await modules.play(frieren, 1);
      expect(store.shows, [1]);
      await modules.remove(module);
      expect(store.shows, isEmpty);
      expect(store.scripts, isEmpty);
      expect(modules.modules, isEmpty);
      expect(jsonDecode(store.text!)['choices'], isEmpty);
    });
  });

  group('what is behind a link', () {
    test('is tried out before it is added', () async {
      server
        ..add(moduleFile('one'))
        ..add(moduleFile('broken'));
      final found = await modules.open(Uri.parse('https://example.com/one.json'));
      expect((found as FoundModule).module.name, 'one');
      expect((one.started, one.running), (1, 0));
      expect(modules.modules, isEmpty);
      await expectLater(
          modules.open(Uri.parse('https://example.com/broken.json')),
          fails(contains('can\'t be run')));
      // Nobody wrote whether it starts with http:// or https://.
      await modules.open(Uri.parse('http://example.com/one.json'),
          isGuess: true);
    });

    test('can be a list, all of which is added at once', () async {
      server
        ..add(moduleFile('one'))
        ..add(moduleFile('two'))
        ..files['https://example.com/list.json'] = {
          'name': 'List',
          'modules': [
            {'name': 'Two', 'url': 'two.json'},
            {'name': 'Gone', 'url': 'gone.json'},
            {'name': 'One', 'url': 'one.json'},
          ],
        };
      await add('one');
      final list = (await modules.open(
              Uri.parse('https://example.com/list.json')) as FoundRepository)
          .repository;
      final problems = await modules.addAll(list);
      expect(problems.keys.single.name, 'Gone');
      expect(modules.modules.map((module) => module.name), ['one', 'two']);
      modules = await start();
      expect(modules.modules, hasLength(2));
    });

    test('can be a newer version', () async {
      server.add(moduleFile('one'));
      final module = await add('one');
      await modules.prefer(
          module, ModuleStream(address: Uri.parse('https://a.b'), name: 'DUB'));
      await modules.setOn(modules.modules.single, false);
      await modules.lookForUpdates();
      expect(modules.updates, isEmpty);

      server.add(moduleFile('one', version: '1.1'));
      // It isn't looked for all the time.
      await modules.lookForUpdates();
      expect(modules.updates, isEmpty);
      modules = await start();
      await modules.lookForUpdates();
      expect(modules.updates.values.single.module.version, '1.1');
      // Nothing changes before somebody says so.
      expect(modules.modules.single.definition.version, '1.0');
      await modules.update(modules.modules.single);
      final updated = modules.modules.single;
      expect((updated.definition.version, updated.isOn, updated.stream),
          ('1.1', false, 'DUB'));
      expect(modules.updates, isEmpty);
    });

    test('isn\'t a newer version when it doesn\'t work', () async {
      server
        ..add(moduleFile('one', version: '2.0'))
        ..files['https://example.com/one.js'] = 'broken';
      await add('one');
      await modules.lookForUpdates();
      expect(modules.updates, isEmpty);
    });

    test('is remembered when it is a list', () async {
      final address = Uri.parse('https://example.com/list.json');
      ModuleRepository list(String name) => ModuleRepository(
          address: address, name: name, author: '', modules: []);
      await modules.addRepository(list('Old'));
      await modules.addRepository(list('New'));
      modules = await start();
      expect(modules.repositories.single.name, 'New');
      await modules.removeRepository(modules.repositories.single);
      expect((await start()).repositories, isEmpty);
    });
  });

  group('looking for a show', () {
    test('finds it and its episodes', () async {
      await add('one');
      final search = await modules.search(frieren);
      expect(search.source!.listing.episodes.keys, [1, 2, 3]);
      expect(modules.sources[1]!.module.name, 'one');
      final other = await modules.search(show(2, 'Something else'));
      expect(other.source, isNull);
      expect((other.hasCandidates, other.problems.isEmpty), (false, true));
    });

    test('happens only once in a while, and again after a change', () async {
      final module = await add('one');
      await modules.search(frieren);
      final asked = one.asked.length;
      await modules.search(frieren);
      expect(one.asked, hasLength(asked));

      await modules.setOn(module, false);
      expect(modules.sources, isEmpty);
      expect(modules.canPlay, isFalse);
      expect((await modules.search(frieren)).source, isNull);
      expect(one.asked, hasLength(asked));

      await modules.setOn(modules.modules.single, true);
      expect((await modules.search(frieren)).source, isNotNull);
    });

    test('goes by the order of the list, and one can\'t stop the others',
        () async {
      await add('one');
      await add('two');
      expect((await modules.search(frieren)).source!.module.name, 'one');
      await modules.move(1, 0);
      expect(modules.modules.map((module) => module.name), ['two', 'one']);
      expect((await modules.search(frieren)).source!.module.name, 'two');

      two.isOff = true;
      await modules.move(1, 0);
      await modules.move(1, 0);
      final search = await modules.search(frieren);
      expect(search.source!.module.name, 'one');
      expect(search.problems.single.$1.name, 'two');
      expect(search.problems.single.$2.message, 'The site is off');
    });

    test('doesn\'t wait long for a slow one when another has it', () async {
      one.holds = Completer();
      addTearDown(one.holds!.complete);
      await add('one');
      await add('two');
      final clock = Stopwatch()..start();
      expect((await modules.search(frieren)).source!.module.name, 'two');
      expect(clock.elapsed, lessThan(const Duration(seconds: 6)));
    });

    test('goes on to the rest of a long list while one is slow', () async {
      final silent = FakeSite()..holds = Completer();
      final nothing = FakeSite()..shows = [];
      addTearDown(silent.holds!.complete);
      modules = ModulesController(
        store: store,
        server: server,
        startScript: FakeSites({
          'silent': silent,
          for (var i = 1; i <= 5; i++) 'nothing $i': nothing,
          'one': one,
          'two': two,
        }).start,
        rest: Duration.zero,
        detailsOf: (id, {total}) async => const [],
      );
      for (final name in [
        'silent', 'nothing 1', 'nothing 2', 'nothing 3', 'nothing 4', //
        'nothing 5', 'one', 'two',
      ]) {
        await add(name);
      }
      final clock = Stopwatch()..start();
      expect((await modules.search(frieren)).source!.module.name, 'one');
      expect(clock.elapsed, lessThan(const Duration(seconds: 6)));
      // One that comes after the one that has it doesn't have to be asked.
      expect(two.asked, isEmpty);
    });

    test('says when the one that was meant can\'t be opened', () async {
      final broken = _Broken();
      modules = ModulesController(
        store: store,
        server: server,
        startScript: FakeSites({'one': broken}).start,
        rest: Duration.zero,
        detailsOf: (id, {total}) async => const [],
      );
      await add('one');
      await modules.play(frieren, 1);
      broken.isBroken = true;
      modules = ModulesController(
        store: store,
        server: server,
        startScript: FakeSites({'one': broken}).start,
        rest: Duration.zero,
        detailsOf: (id, {total}) async => const [],
      );
      await modules.init();
      final search = await modules.search(frieren);
      expect((search.source, search.hasCandidates), (null, true));
      expect(search.problems.single.$2.message, 'Too busy');
      // Where it played from the last time is still worth a try.
      expect(playable(1), [1, 2, 3]);
    });

    test('prefers the original sound, and the year that is meant', () async {
      one
        ..shows = [
          {'title': 'Fruits Basket (Dub)', 'href': 'dub'},
          {'title': 'Fruits Basket', 'href': 'old'},
          {'title': 'Fruits Basket', 'href': 'new'},
        ]
        ..years = {'old': 'Jul 5, 2001', 'new': 'Apr 6, 2019'}
        ..episodes = {
          for (final show in ['dub', 'old', 'new'])
            show: [
              {'number': 1, 'href': '$show 1'},
            ],
        };
      await add('one');
      Future<String> found(String airDate, int id) async =>
          (await modules.search(show(id, 'Fruits Basket', airDate: airDate)))
              .source!
              .listing
              .show
              .id;
      expect(await found('2019-04-06', 1), 'new');
      expect(await found('2001-07-05', 2), 'old');
    });
  });

  group('a show that somebody has chosen', () {
    test('is remembered, with its season', () async {
      one
        ..shows = [
          {'title': 'Cutie', 'href': 'a'},
          {'title': 'Cutie Honey Universe', 'href': 'b'},
        ]
        ..episodes = {
          'a': [
            for (var i = 1; i <= 2; i++) {'number': i, 'href': 'a$i'},
          ],
          'b': [
            for (var season = 1; season <= 2; season++)
              for (var i = 1; i <= 3; i++)
                {'number': i, 'href': 'b$season-$i'},
          ],
        };
      final module = await add('one');
      final cutie = show(3, 'Cutie Honey');
      final search = await modules.search(cutie);
      expect((search.source, search.hasCandidates), (null, true));

      final found = (await modules.candidates(module, cutie))
          .firstWhere((show) => show.id == 'b');
      expect(await modules.seasonsToChoose(cutie, module, found),
          {1: 3, 2: 3});
      final chosen = await modules.choose(cutie, module, found, season: 2);
      expect(chosen.source!.listing.episodes[1]!.id, 'b2-1');

      modules = await start();
      expect((await modules.search(cutie)).source!.listing.season, 2);
      // It isn't used any longer once the site doesn't have it any more.
      one.episodes = {};
      modules = await start();
      expect((await modules.search(cutie)).source, isNull);
    });

    test('can go by another name, and only has its season asked for if need be',
        () async {
      one.shows = [
        {'title': 'The Fourth Season', 'href': 'x'},
        {'title': 'Sousou no Frieren', 'href': 's1'},
      ];
      final module = await add('one');
      final other = show(4, 'Journey');
      expect(await modules.candidates(module, other), isEmpty);
      final [found] =
          await modules.candidates(module, other, title: 'no frieren');
      expect(found.id, 's1');
      expect(await modules.seasonsToChoose(other, module, found), isEmpty);
      await modules.choose(other, module, found);
      expect(playable(4), [1, 2, 3]);

      one.episodes = {};
      await expectLater(modules.seasonsToChoose(other, module, found),
          fails('“Sousou no Frieren” has no episodes'));
    });

    test('can be in none of them', () async {
      final module = await add('one');
      await modules.play(frieren, 1);
      expect((await modules.chooseNone(frieren)).source, isNull);
      expect(playable(1), isEmpty);
      expect(modules.isNowhere(1), isTrue);
      expect(modules.isNowhere(2), isFalse);

      modules = await start();
      expect(modules.isNowhere(1), isTrue);
      expect((await modules.search(frieren)).source, isNull);
      final [found] = await modules.candidates(module, frieren);
      await modules.choose(frieren, module, found);
      expect(modules.isNowhere(1), isFalse);
      expect(playable(1), [1, 2, 3]);
    });
  });

  group('playing', () {
    test('gets the address of an episode', () async {
      await add('one');
      await modules.search(frieren);
      final video = await modules.play(frieren, 2);
      expect('${video.stream.address}', 'https://media.example/e2.m3u8');
      expect((video.module.name, video.nameOf(video.stream)),
          ('one', 'Stream 1'));
      await expectLater(
          modules.play(frieren, 9), fails('Episode 9 has no video yet'));
      // Nobody has looked for this one before.
      one.shows.add({'title': 'Another', 'href': 's1'});
      expect('${(await modules.play(show(5, 'Another'), 3)).stream.address}',
          contains('/e3.'));
    });

    test('knows after a restart where a show played from', () async {
      await add('one');
      await modules.search(frieren);
      expect(store.shows, isEmpty);
      await modules.play(frieren, 2);
      expect(store.shows, [1]);

      modules = await start();
      one.asked.clear();
      expect(modules.sources, isEmpty);
      expect(playable(1), [1, 2, 3]);
      expect(playable(2), isEmpty);
      await modules.play(frieren, 3);
      expect(one.asked, ['extractStreamUrl e3']);

      // One that is off has nothing to play.
      await modules.setOn(modules.modules.single, false);
      expect(playable(1), isEmpty);
      await modules.setOn(modules.modules.single, true);
      expect(playable(1), [1, 2, 3]);

      one.shows = [];
      await modules.search(frieren);
      expect(playable(1), isEmpty);
      expect(store.shows, isEmpty);
    });

    test('looks again when the site has changed', () async {
      await add('one');
      await modules.play(frieren, 1);
      one
        ..missing = {'e1', 'e2', 'e3'}
        ..shows = [
          {'title': 'Frieren: Beyond Journey\'s End', 'href': 'new'},
        ]
        ..episodes = {
          'new': [
            {'number': 1, 'href': 'new1'},
          ],
        };
      modules = await start();
      expect('${(await modules.play(frieren, 1)).stream.address}',
          contains('/new1.'));
      expect(playable(1), [1]);
      await expectLater(
          modules.play(frieren, 2), fails('Episode 2 has no video yet'));
    });

    test('goes on to the next module that has the show', () async {
      await add('one');
      await add('two');
      await modules.search(frieren);
      one.missing = {'e2'};
      final video = await modules.play(frieren, 2);
      expect(video.module.name, 'two');
      expect(modules.sourceOf(1)!.module.name, 'two');
      // From now on it is the one that is asked.
      one.asked.clear();
      await modules.play(frieren, 3);
      expect(one.asked, isEmpty);

      two.isOff = true;
      one.missing = {'e1', 'e2', 'e3'};
      await expectLater(modules.play(frieren, 1), fails('The site is off'));
    });

    test('keeps to the module that somebody has chosen', () async {
      final module = await add('one');
      await add('two');
      await modules.choose(frieren, module,
          const ModuleShow(id: 's1', title: 'Frieren: Beyond Journey\'s End'));
      one.missing = {'e2'};
      await expectLater(
          modules.play(frieren, 2), fails(contains('found no video')));
      expect(two.asked, isEmpty);
    });

    test('says why it can\'t', () async {
      await expectLater(
          modules.play(frieren, 1), fails('Episode 1 has no video yet'));
      await add('one');
      one.isOff = true;
      await expectLater(modules.play(frieren, 1), fails('The site is off'));
    });

    test('takes the stream that was chosen last, or else the best of the first',
        () async {
      Map<String, String> stream(String name) =>
          {'title': name, 'streamUrl': 'https://media.example/$name'};
      one.streams = {
        'e1': {
          'streams': [
            for (final name in ['SUB 480p', 'SUB 1080p', 'SUB 720p', 'DUB 2160p'])
              stream(name),
          ],
        },
        'e2': {
          'streams': [stream('SUB 1080p'), stream('DUB 2160p')],
        },
        'e3': {
          'streams': [stream('SUB 720p')],
        },
      };
      final module = await add('one');
      final first = await modules.play(frieren, 1);
      expect(first.streams, hasLength(4));
      expect(first.stream.name, 'SUB 1080p');

      await modules.prefer(module, first.streams.last);
      modules = await start();
      expect((await modules.play(frieren, 1)).stream.name, 'DUB 2160p');
      expect((await modules.play(frieren, 2)).stream.name, 'DUB 2160p');
      expect((await modules.play(frieren, 3)).stream.name, 'SUB 720p');
    });
  });

  group('the script of a module', () {
    test('stays ready for a while', () async {
      modules = await start(rest: const Duration(milliseconds: 100));
      await add('one');
      await modules.play(frieren, 1);
      await modules.play(frieren, 2);
      expect((one.started, one.running), (1, 1));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(one.running, 0);
      await modules.play(frieren, 3);
      expect(one.started, 2);
      // One that has been changed, turned off or deleted has to go at once.
      await modules.add(foundModule('one', version: '2.0'));
      await pumpEventQueue();
      expect(one.running, 0);
      await modules.play(frieren, 3);
      await modules.setOn(modules.modules.single, false);
      await pumpEventQueue();
      expect(one.running, 0);
    });

    test('is started again when it had to be stopped', () async {
      final sites = FakeSites({'one': one});
      final engines = <FakeEngine>[];
      modules = ModulesController(
        store: store,
        server: server,
        startScript: (script, {required ask, required name}) async {
          final engine = await sites.start(script, ask: ask, name: name);
          engines.add(engine as FakeEngine);
          return engine;
        },
        detailsOf: (id, {total}) async => const [],
      );
      await add('one');
      await modules.play(frieren, 1);
      engines.single.close();
      await modules.play(frieren, 2);
      expect(engines, hasLength(2));
      await modules.setOn(modules.modules.single, false);
    });

    test('says whether it works', () async {
      final module = await add('one');
      expect(await modules.test(module),
          'It works, and has 3 episodes of “Frieren: Beyond Journey\'s End”');
      one.shows = [
        {'title': 'Your Name.', 'href': 'f1'},
      ];
      expect(await modules.test(module), 'It works, and has “Your Name.”');
      one.missing = {'f1'};
      await expectLater(modules.test(module),
          fails(startsWith('It finds episodes, but no video. The module')));
      one.episodes = {};
      await expectLater(modules.test(module),
          fails('It finds shows, but no episodes'));
      // One that is only about a show the site doesn't have.
      one.mistakes.add('No such show');
      await expectLater(modules.test(module),
          fails('It finds shows, but no episodes'));
      one.shows = [];
      await expectLater(modules.test(module), fails('It finds no shows'));
      one.mistakes.addAll(['It took too long', 'It has stopped']);
      await expectLater(modules.test(module),
          fails('It finds no shows. It took too long'));
      one.isOff = true;
      await expectLater(modules.test(module),
          fails('It finds no shows. The site is off'));
    });
  });
}
