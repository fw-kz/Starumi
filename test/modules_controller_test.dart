import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/services/modules/module_client.dart';
import 'package:kazumi/services/modules/module_definition.dart';
import 'package:kazumi/services/modules/module_link.dart';
import 'package:kazumi/services/modules/module_server.dart';

import 'support/fake_jellyfin.dart';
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

void main() {
  late FakeJellyfin jellyfin;
  late FakeStore store;
  late FakeAccounts accounts;
  late ModulesController modules;
  final frieren = show(1, 'Frieren: Beyond Journey\'s End');

  /// The app after a start.
  Future<ModulesController> start() async {
    final modules = ModulesController(
      store: store,
      accounts: accounts,
      server: const ModuleServer(
          createClient: HttpClient.new, timeout: Duration(seconds: 2)),
      detailsOf: (id, {total}) async => const [],
    );
    await modules.init();
    return modules;
  }

  Map<String, String> entered(FakeJellyfin server) => {
        'server': server.address,
        'username': 'kaito',
        'password': 'pass word',
      };

  Future<AddedModule> addJellyfin({String id = 'jellyfin', FakeJellyfin? on}) async {
    final module = ModuleDefinition.read({...exampleModule('jellyfin'), 'id': id});
    final account = await modules.trySignIn(module, entered(on ?? jellyfin));
    await modules.add(
      FoundModule(module, address: Uri.parse('https://example.com/$id.json')),
      account: account,
    );
    return modules.moduleWith(id)!;
  }

  List<int> playable(int showId) =>
      modules.sourceOf(showId)?.listing.episodes.keys.toList() ?? const [];

  setUp(() async {
    jellyfin = await FakeJellyfin.start();
    store = FakeStore();
    accounts = FakeAccounts();
    modules = await start();
  });
  tearDown(() => jellyfin.stop());

  test('keeps modules, but nothing of the sign-in beside them', () async {
    await addJellyfin();
    expect(store.text, isNot(contains('secret-token')));
    expect(store.text, isNot(contains('pass word')));
    expect(accounts.values['jellyfin'], isNot(contains('password')));

    modules = await start();
    final module = modules.modules.single;
    expect((module.name, module.isReady), ('Jellyfin', true));
    expect('${module.link}', 'https://example.com/jellyfin.json');
    expect(module.account!['token'], 'secret-token');
  });

  test('forgets what an app that was deleted has left in the Keychain',
      () async {
    accounts.values['jellyfin'] = {'token': 'old'};
    await start();
    expect(accounts.values, isEmpty);
  });

  test('leaves out what can\'t be read any more', () async {
    await addJellyfin();
    final state = jsonDecode(store.text!) as Map<String, dynamic>;
    (state['modules'] as List).add({'file': {'format': 'other'}});
    state['choices'] = [
      {'id': 'x'},
      5,
    ];
    store.text = jsonEncode(state);
    expect((await start()).modules, hasLength(1));
    store.text = 'nonsense';
    expect((await start()).modules, isEmpty);
  });

  test('finds a show and gets the address of an episode', () async {
    await addJellyfin();
    final search = await modules.search(frieren);
    expect(search.source!.listing.episodes.keys, [1, 2, 3]);
    expect(modules.sources[1]!.module.id, 'jellyfin');
    final stream = await modules.play(frieren, 2);
    expect('${stream.address}', contains('/Videos/e2/stream'));
    await expectLater(modules.play(frieren, 9), throwsA(isA<ModuleFailure>()));
    await expectLater(modules.play(show(2, 'Something else'), 1),
        throwsA(isA<ModuleFailure>()));
  });

  test('knows a show that was played after a restart as well', () async {
    await addJellyfin();
    await modules.search(frieren);
    expect(store.shows, isEmpty);
    await modules.play(frieren, 2);
    expect(store.shows, [1]);

    modules = await start();
    final asked = jellyfin.asked.length;
    expect(modules.sources, isEmpty);
    expect(playable(1), [1, 2, 3]);
    expect(playable(2), isEmpty);
    await modules.play(frieren, 3);
    // Only for the address of the video, and whether it is there.
    expect(jellyfin.asked.skip(asked).map((address) => address.path),
        ['/Items/e3/PlaybackInfo', '/Videos/e3/stream']);

    // The library was built anew, so that everything in it has another id.
    jellyfin.shows = [
      {'Id': 'new', 'Name': 'Frieren: Beyond Journey\'s End', 'Type': 'Series'},
    ];
    jellyfin.episodes = {
      'new': [
        {'Id': 'new1', 'IndexNumber': 1, 'ParentIndexNumber': 1},
      ],
    };
    jellyfin.missing = {'e1', 'e2', 'e3'};
    // Both for those who were in the app all along and those who weren't.
    for (final before in [modules, await start()]) {
      modules = before;
      expect('${(await modules.play(frieren, 1)).address}',
          contains('/Videos/new1/'));
      await expectLater(
          modules.play(frieren, 2), throwsA(isA<ModuleFailure>()));
    }

    // One that is off has nothing to play.
    modules = await start();
    await modules.setOn(modules.modules.single, false);
    expect(playable(1), isEmpty);
    await modules.setOn(modules.modules.single, true);
    expect(playable(1), [1]);

    jellyfin.shows = [];
    await modules.search(frieren);
    expect(playable(1), isEmpty);
    expect(store.shows, isEmpty);
  });

  test('looks for a show that is played without having been looked for',
      () async {
    await addJellyfin();
    expect('${(await modules.play(frieren, 2)).address}', contains('/e2/'));
    // One that isn't in the library any more is only looked for once more.
    jellyfin.missing = {'e3'};
    final asked = jellyfin.asked.length;
    await expectLater(
      modules.play(frieren, 3),
      throwsA(isA<ModuleFailure>()
          .having((failure) => failure.isMissing, 'isMissing', isTrue)),
    );
    expect(jellyfin.asked.length - asked, lessThan(5));

    await jellyfin.stop();
    await expectLater(
      modules.play(show(8, 'Something else'), 1),
      throwsA(isA<ModuleFailure>().having((failure) => failure.message,
          'message', contains('doesn\'t answer'))),
    );
    jellyfin = await FakeJellyfin.start();
  });

  test('asks only once in a while, and again after a change', () async {
    final module = await addJellyfin();
    await modules.search(frieren);
    final asked = jellyfin.asked.length;
    await modules.search(frieren);
    expect(jellyfin.asked, hasLength(asked));

    await modules.setOn(module, false);
    expect(modules.sources, isEmpty);
    expect(modules.canPlay, isFalse);
    expect((await modules.search(frieren)).source, isNull);
    expect(jellyfin.asked, hasLength(asked));

    await modules.setOn(modules.modules.single, true);
    expect((await modules.search(frieren)).source, isNotNull);
  });

  test('has nothing for a show it doesn\'t know', () async {
    await addJellyfin();
    final search = await modules.search(show(2, 'Something else'));
    expect(search.source, isNull);
    expect(search.hasCandidates, isFalse);
    expect(search.problems, isEmpty);
  });

  test('asks in the order of the list, and one can\'t stop the others',
      () async {
    final other = await FakeJellyfin.start();
    await addJellyfin(id: 'other', on: other);
    await addJellyfin();
    expect((await modules.search(frieren)).source!.module.id, 'other');
    await modules.move(1, 0);
    expect(modules.modules.map((module) => module.id), ['jellyfin', 'other']);
    expect((await modules.search(frieren)).source!.module.id, 'jellyfin');
    await modules.move(1, 0);

    await other.stop();
    final search = await modules.search(frieren);
    expect(search.source!.module.id, 'jellyfin');
    expect(search.problems.single.$1.id, 'other');
    expect(search.problems.single.$2.message, contains('doesn\'t answer'));
  });

  test('remembers what was chosen for a show', () async {
    jellyfin.shows = [
      {'Id': 'a', 'Name': 'Cutie', 'Type': 'Series'},
      {'Id': 'b', 'Name': 'Cutie Honey Universe', 'Type': 'Series'},
    ];
    jellyfin.episodes = {
      'a': [
        for (var i = 1; i <= 2; i++)
          {'Id': 'a$i', 'IndexNumber': i, 'ParentIndexNumber': 1},
      ],
      'b': [
        for (var season = 1; season <= 2; season++)
          for (var i = 1; i <= 3; i++)
            {
              'Id': 'b$season-$i',
              'IndexNumber': i,
              'ParentIndexNumber': season,
            },
      ],
    };
    await addJellyfin();
    final cutie = show(3, 'Cutie Honey');
    final search = await modules.search(cutie);
    expect(search.source, isNull);
    expect(search.hasCandidates, isTrue);

    final module = modules.modules.single;
    final found = (await modules.candidates(module, cutie)).single;
    expect(found.id, 'b');
    expect(await modules.seasonsToChoose(cutie, module, found), {1: 3, 2: 3});
    final chosen = await modules.choose(cutie, module, found, season: 2);
    expect(chosen.source!.listing.episodes[1]!.id, 'b2-1');

    modules = await start();
    expect((await modules.search(cutie)).source!.listing.season, 2);
    // It isn't used any longer once it is gone from the library.
    jellyfin.episodes = {};
    modules = await start();
    expect((await modules.search(cutie)).source, isNull);
  });

  test('finds by another name, and only asks for a season if need be',
      () async {
    jellyfin.shows = [
      {'Id': 'x', 'Name': 'The Fourth Season', 'Type': 'Series'},
      {'Id': 's1', 'Name': 'Sousou no Frieren', 'Type': 'Series'},
    ];
    final module = await addJellyfin();
    final other = show(4, 'Journey');
    expect(await modules.candidates(module, other), isEmpty);
    final [found] =
        await modules.candidates(module, other, title: 'no frieren');
    expect(found.id, 's1');
    expect(await modules.seasonsToChoose(other, module, found), isEmpty);
    // It could be the special that the library keeps with the show.
    expect(
      await modules.seasonsToChoose(
          show(5, 'Journey', format: 'SPECIAL'), module, found),
      {0: 1, 1: 3},
    );
    await modules.choose(other, module, found);
    expect(playable(4), [1, 2, 3]);

    jellyfin.episodes = {};
    await expectLater(modules.seasonsToChoose(other, module, found),
        throwsA(isA<ModuleFailure>()));
  });

  test('a show can be in none of them', () async {
    final module = await addJellyfin();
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

  test('notices when it has to sign in again', () async {
    await addJellyfin();
    jellyfin.token = 'another';
    final search = await modules.search(frieren);
    expect(search.problems.single.$2.needsSignIn, isTrue);
    expect(modules.modules.single.needsSignIn, isTrue);
    expect(modules.canPlay, isFalse);

    await modules.signIn(modules.modules.single, entered(jellyfin));
    expect(modules.modules.single.isReady, isTrue);
    expect((await modules.search(frieren)).source, isNotNull);

    await modules.signOut(modules.modules.single);
    expect(accounts.values, isEmpty);
    expect(modules.modules.single.needsSignIn, isTrue);
  });

  test('takes everything along when a module is deleted', () async {
    final module = await addJellyfin();
    await modules.choose(
        frieren, module, const ModuleShow({'id': 's1', 'title': 'Frieren'}));
    await modules.play(frieren, 1);
    expect(store.shows, [1]);
    await modules.remove(module);
    expect(store.shows, isEmpty);
    expect(modules.modules, isEmpty);
    expect(accounts.values, isEmpty);
    expect(jsonDecode(store.text!)['choices'], isEmpty);
  });

  test('takes a folder without seasons for the season it was chosen for',
      () async {
    jellyfin.shows = [
      {'Id': 'a', 'Name': 'Frieren 2026', 'Type': 'Series'},
    ];
    jellyfin.episodes = {
      'a': [
        for (var i = 1; i <= 2; i++) {'Id': 'a$i', 'IndexNumber': i},
      ],
    };
    final module = await addJellyfin();
    final second = show(5, 'Frieren: Beyond Journey\'s End Season 2');
    expect((await modules.search(second)).source, isNull);
    final folder = (await modules.candidates(module, second)).single;
    expect(await modules.seasonsToChoose(second, module, folder), isEmpty);
    await modules.choose(second, module, folder);
    expect(playable(5), [1, 2]);
  });

  test('says whether a module works', () async {
    final module = await addJellyfin();
    expect(await modules.test(module),
        'It works, and has 4 episodes of “Frieren: Beyond Journey\'s End”');
    jellyfin.shows = [
      {'Id': 'f1', 'Name': 'Your Name.', 'Type': 'Movie'},
    ];
    expect(await modules.test(module), 'It works, and has “Your Name.”');
    jellyfin.shows = [
      {'Id': 's1', 'Name': 'Another', 'Type': 'Series'},
    ];
    expect(await modules.test(module),
        'It works, and has 4 episodes of “Another”');
    jellyfin.shows = [];
    expect(await modules.test(module),
        'The server answers, but it has no shows yet');
    await jellyfin.stop();
    await expectLater(modules.test(module), throwsA(isA<ModuleFailure>()));
  });

  group('a newer version', () {
    late HttpServer files;
    late Map<String, dynamic> file;

    setUp(() async {
      files = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      files.listen((request) => request.response
        ..write(jsonEncode(file))
        ..close());
    });
    tearDown(() => files.close(force: true));

    Future<AddedModule> addFromLink() async {
      file = exampleModule('jellyfin');
      final found = await modules
          .open(Uri.parse('http://127.0.0.1:${files.port}/jellyfin.json'));
      await modules.add(found as FoundModule,
          account: await modules.trySignIn(found.module, entered(jellyfin)));
      return modules.modules.single;
    }

    test('is offered and keeps the sign-in', () async {
      final module = await addFromLink();
      file = {...exampleModule('jellyfin'), 'version': '1.1', 'name': 'New'};
      await modules.lookForUpdates();
      expect(modules.updates['jellyfin']!.module.version, '1.1');
      // Nothing changes before somebody says so.
      expect(modules.modules.single.name, 'Jellyfin');
      await modules.update(module);
      expect(modules.modules.single.name, 'New');
      expect(modules.modules.single.isReady, isTrue);
      expect(modules.updates, isEmpty);
    });

    test('that goes to another server doesn\'t get the sign-in', () async {
      final module = await addFromLink();
      file = {
        ...exampleModule('jellyfin'),
        'version': '2',
        'baseUrl': 'https://example.com',
      };
      await modules.lookForUpdates();
      await modules.update(module);
      expect(modules.modules.single.needsSignIn, isTrue);
      expect(accounts.values, isEmpty);
    });

    test('isn\'t offered when it is the same or another module', () async {
      await addFromLink();
      await modules.lookForUpdates();
      expect(modules.updates, isEmpty);
      file = {...exampleModule('jellyfin'), 'version': '3', 'id': 'other'};
      modules = await start();
      await modules.lookForUpdates();
      expect(modules.updates, isEmpty);
    });
  });

  test('keeps lists of modules', () async {
    final address = Uri.parse('https://example.com/list.json');
    ModuleRepository list(String name) =>
        ModuleRepository(address: address, name: name, author: '', modules: []);
    await modules.addRepository(list('Old'));
    await modules.addRepository(list('New'));
    modules = await start();
    expect(modules.repositories.single.name, 'New');
    await modules.removeRepository(modules.repositories.single);
    expect((await start()).repositories, isEmpty);
  });
}
