import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/modules/module_engine.dart';
import 'package:kazumi/services/modules/module_failure.dart';
import 'package:kazumi/services/modules/module_web.dart';

import 'support/real_javascript.dart';

/// These run scripts with the engine that iOS has as well.
void main() {
  final asked = <ModuleRequest>[];

  /// What the site answers.
  late FutureOr<ModuleAnswer> Function(ModuleRequest request) site;

  ModuleAnswer answer(
    String text, {
    int status = 200,
    Map<String, String> headers = const {'Content-Type': 'text/html'},
    List<int>? bytes,
    Uri? address,
  }) =>
      ModuleAnswer(
        status: status,
        address: address ?? Uri.parse('https://site.example/'),
        headers: headers,
        bytes: Uint8List.fromList(bytes ?? utf8.encode(text)),
      );

  setUp(() {
    asked.clear();
    site = (_) => answer('');
  });

  Future<ScriptEngine> start(
    String script, {
    Duration timeLimit = const Duration(seconds: 10),
    Duration patience = const Duration(seconds: 20),
  }) async {
    final engine = await startScript(
      script,
      timeLimit: timeLimit,
      patience: patience,
      ask: (request) async {
        asked.add(request);
        return site(request);
      },
    );
    addTearDown(engine.close);
    return engine;
  }

  /// What the body of a search returns, for the title "word".
  Future<Object?> run(String body) async {
    final engine = await start('async function searchResults(word) { $body }');
    final text = await engine.call('searchResults', ['word']);
    try {
      return jsonDecode(text);
    } on FormatException {
      return text;
    }
  }

  Matcher fails(Object message) => throwsA(isA<ModuleFailure>()
      .having((failure) => failure.message, 'message', message));

  group('a script', () {
    test('is asked for what it has, however that is written', () async {
      final engine = await start('''
        async function searchResults(title) { return [{title, href: 1}]; }
        const extractEpisodes = async (id) => JSON.stringify([id]);
        let extractDetails = function (page) { return page.length; };
        var extractStreamUrl = 'not a function';
      ''');
      expect(engine.functions, {
        'searchResults': true,
        'extractDetails': false,
        'extractEpisodes': true,
      });
      expect(await engine.call('searchResults', ['呪術廻戦 “2” \u{1F980}']),
          '[{"title":"呪術廻戦 “2” \u{1F980}","href":1}]');
      expect(await engine.call('extractEpisodes', ['a']), '["a"]');
      expect(await engine.call('extractDetails', ['four']), '4');
    });

    test('that can\'t be read says where the mistake is', () async {
      await expectLater(start('function searchResults( {'),
          fails(contains('can\'t be run')));
      await expectLater(start('\n\nnothing.here()'),
          fails(allOf(contains('nothing'), contains('line 3'))));
    });

    test('can fail without stopping', () async {
      final engine = await start('''
        async function searchResults(title) {
          if (title === 'a') throw new Error('Site changed');
          if (title === 'b') return Promise.reject('no');
          if (title === 'c') return undefined.length;
          return 'fine';
        }
      ''');
      await expectLater(
          engine.call('searchResults', ['a']), fails('Site changed'));
      await expectLater(engine.call('searchResults', ['b']), fails('no'));
      await expectLater(engine.call('searchResults', ['c']),
          fails(contains('undefined')));
      expect(await engine.call('searchResults', ['d']), 'fine');
    });

    test('doesn\'t get beyond its own', () async {
      expect(
        await run('''
          return ['tell', 'window', 'document', 'process', 'require',
              'XMLHttpRequest', 'webkit', 'ObjC']
              .filter((name) => name in globalThis);
        '''),
        isEmpty,
      );
    });

    test('has a place of its own', () async {
      final one = await start('var n = 0; '
          'async function searchResults() { return ++n; }');
      final other = await start('var n = 10; '
          'async function searchResults() { return ++n; }');
      expect(await one.call('searchResults', []), '1');
      expect(await one.call('searchResults', []), '2');
      expect(await other.call('searchResults', []), '11');
    });
  });

  group('a script that never ends', () {
    const limit = Duration(milliseconds: 300);

    test('is stopped, and the app goes on meanwhile', () async {
      var ticks = 0;
      final clock = Timer.periodic(
          const Duration(milliseconds: 20), (_) => ticks++);
      addTearDown(clock.cancel);
      for (final work in [
        'while (true) {}',
        'await fetch("https://a.example"); while (true) {}',
        'await new Promise((done) => setTimeout(done, 5)); while (true) {}',
      ]) {
        final engine = await start(
            'async function searchResults() { $work }',
            timeLimit: limit);
        await expectLater(
            engine.call('searchResults', []), fails(contains('too long')));
        // What is left of it can't be used any more.
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(engine.isRunning, isFalse);
      }
      expect(ticks, greaterThan(20));
      await expectLater(start('while (true) {}', timeLimit: limit),
          fails(contains('too long')));
    });

    test('doesn\'t hold up another one', () async {
      final other = await start(
          'async function searchResults() { return "fine"; }',
          timeLimit: limit);
      final endless = await start(
          'async function searchResults() { while (true) {} }',
          timeLimit: const Duration(seconds: 1));
      final last = await start('async function searchResults() {}',
          timeLimit: limit);
      var isStopped = false;
      final end = endless
          .call('searchResults', [])
          .then<Object>((_) => '', onError: (Object failure) => failure)
          .whenComplete(() => isStopped = true);
      expect(await other.call('searchResults', []), 'fine');
      expect(isStopped, isFalse);
      last.close();
      expect('${await end}', contains('too long'));
      expect(await other.call('searchResults', []), 'fine');
    });

    test('is given up when it only waits', () async {
      final engine = await start(
        'async function searchResults() { await new Promise(() => {}); }',
        patience: limit,
      );
      await expectLater(
          engine.call('searchResults', []), fails(contains('too long')));
    });
  });

  test('closing ends what is going on', () async {
    final waits = Completer<ModuleAnswer>();
    site = (_) => waits.future;
    final engine = await start('async function searchResults() '
        '{ return (await fetchv2("https://a.example")).text(); }');
    final call = engine.call('searchResults', []);
    final ends = expectLater(call, fails(contains('stopped')));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(engine.isRunning, isTrue);
    engine.close();
    expect(engine.isRunning, isFalse);
    await ends;
    waits.complete(answer('late'));
    await expectLater(
        engine.call('searchResults', []), fails(contains('stopped')));
  });

  group('asking a site', () {
    test('with fetch gives the text itself, as Sora does', () async {
      site = (_) => answer('<p>one</p>');
      expect(
        await run('''
          const page = await fetch('https://site.example/a', {'X-A': 1});
          return [page.match(/<p>(.*?)<\\/p>/)[1], page.split('p').length,
              page + '!', page.length, JSON.stringify({page})];
        '''),
        ['one', 3, '<p>one</p>!', 10, '{"page":"<p>one</p>"}'],
      );
      expect(asked.single.address, Uri.parse('https://site.example/a'));
      expect(asked.single.method, 'GET');
      expect(asked.single.headers, {'X-A': '1'});
    });

    test('with fetch gives what Sora gives, down to its kind', () async {
      site = (request) =>
          answer(request.address.path == '/empty' ? '' : 'page', status: 403);
      expect(
        await run('''
          const page = await fetch('https://site.example/a');
          const empty = await fetch('https://site.example/empty');
          return [typeof page, empty ? 'full' : 'empty', page.status,
              'other'.status ?? null, typeof 'other'.text];
        '''),
        ['string', 'empty', 403, null, 'undefined'],
      );
    });

    test('can be done with what Sora makes the others of', () async {
      site = (_) => answer('page', status: 202, headers: {'X-Id': '5'});
      expect(
        await run('''
          const page = await new Promise((resolve, reject) =>
              fetchNative('https://site.example', {}, resolve, reject));
          const answer = await new Promise((resolve, reject) =>
              fetchV2Native('https://site.example', {}, 'POST', 'a=1', true,
                  'utf-8', resolve, reject));
          const own = await fetchv2('https://site.example');
          own._data = 'changed';
          return [page, answer.status, answer.body, answer.headers['X-Id'],
              await own.text()];
        '''),
        ['page', 202, 'page', '5', 'changed'],
      );
    });

    test('with fetch can be used the way browsers do it, too', () async {
      site = (_) => answer('{"a": [1, 2]}', status: 201);
      expect(
        await run('''
          const answer = await fetch('https://site.example', {
            method: 'post', headers: {'X-A': 'b'}, body: 'q=1',
          });
          return [answer.ok, answer.status, (await answer.json()).a[1],
              await answer.text(), JSON.parse(answer).a[0]];
        '''),
        [true, 201, 2, '{"a": [1, 2]}', 1],
      );
      final request = asked.single;
      expect((request.method, request.body, request.isJson),
          ('POST', 'q=1', false));
      expect(request.headers, {'X-A': 'b'});
    });

    test('with fetchv2 gives an answer', () async {
      site = (_) => answer('{"a": 1}',
          status: 404,
          headers: {'Content-Type': 'application/json', 'X-Id': '5'},
          address: Uri.parse('https://site.example/end'));
      expect(
        await run('''
          const answer = await fetchv2('https://site.example', {Referer: 'x'},
              'POST', {b: [2]}, false);
          return [answer.status, answer.ok, answer._data, answer.url,
              answer.headers['content-type'], answer.headers['X-ID'],
              answer.headers.get('x-id'), answer.headers['nothing'] ?? null,
              (await answer.json()).a];
        '''),
        [
          404, false, '{"a": 1}', 'https://site.example/end', //
          'application/json', '5', '5', null, 1,
        ],
      );
      final request = asked.single;
      expect((request.method, request.body), ('POST', '{"b":[2]}'));
      expect((request.isJson, request.follows), (true, false));
      expect(request.headers, {'Referer': 'x'});
    });

    test('several at once keeps them apart', () async {
      site = (request) async {
        final last = request.address.pathSegments.last;
        await Future<void>.delayed(
            Duration(milliseconds: last == 'a' ? 60 : 5));
        return answer(last);
      };
      expect(
        await run('''
          const pages = await Promise.all(['a', 'b', 'c'].map(
              (name) => fetchv2('https://site.example/' + name)));
          return Promise.all(pages.map((page) => page.text()));
        '''),
        ['a', 'b', 'c'],
      );
    });

    test('that fails can be noticed', () async {
      site = (_) => throw const ModuleFailure('a.example doesn\'t answer');
      expect(
        await run('''
          const reasons = [];
          for (const address of ['https://a.example', 'nonsense', undefined]) {
            try { await fetchv2(address); } catch (e) { reasons.push(e.message); }
          }
          return reasons;
        '''),
        [
          'a.example doesn\'t answer', //
          contains('“nonsense” isn\'t an address'),
          contains('isn\'t an address'),
        ],
      );
      expect(asked, hasLength(1));
      // Without a try, it is what people get to read.
      final engine = await start('const searchResults = '
          'async () => (await fetch("https://a.example")).length;');
      await expectLater(engine.call('searchResults', []),
          fails('a.example doesn\'t answer'));
    });

    test('for something else than text gives its bytes', () async {
      site = (_) => answer('', bytes: [0, 255, 200, 10]);
      expect(
        await run('''
          const answer = await fetchv2('https://site.example');
          return [Array.from(await answer.bytes()),
              (await answer.arrayBuffer()).byteLength];
        '''),
        [
          [0, 255, 200, 10],
          4,
        ],
      );
    });

    test('reads what isn\'t written in UTF-8', () async {
      site = (request) => request.address.path == '/named'
          ? answer('',
              bytes: [0xcf, 0xf0, 0xe8],
              headers: {'Content-Type': 'text/html; charset=windows-1251'})
          : answer('', bytes: [0xe9, 0x80]);
      expect(
        await run('''
          return [
            await (await fetchv2('https://site.example/named')).text(),
            await (await fetchv2('https://site.example/', {}, 'GET', null,
                true, 'windows-1252')).text(),
          ];
        '''),
        ['При', 'é€'],
      );
    });

    test('in a hidden browser isn\'t possible, and is said', () async {
      final engine = await start('''
        async function searchResults() {
          try { await networkFetch('https://a.example', 5); }
          catch (e) { return e.message; }
        }
      ''');
      expect(engine.lacks, isEmpty);
      expect(await engine.call('searchResults', []),
          'Starumi has no networkFetch');
      expect(engine.lacks, {'networkFetch'});
    });
  });

  group('around it', () {
    test('there is Base64 of any text', () async {
      expect(
        await run('''
          return [btoa('Zoë ✓'), atob(btoa('Zoë ✓')), atob('YWJj'), atob('YQ'),
              atob('YW\\nJj'), atob('***')];
        '''),
        ['Wm/DqyDinJM=', 'Zoë ✓', 'abc', 'a', 'abc', null],
      );
    });

    test('whoever looks for Sora doesn\'t find it, and that is said', () async {
      final engine = await start('async function searchResults() { '
          'return typeof _0xB4F2 === "function" ? "yes" : "no"; }');
      expect(engine.lacks, isEmpty);
      expect(await engine.call('searchResults', []), 'no');
      expect(engine.lacks, {'_0xB4F2'});
    });

    test('the last mistake that it writes down is kept', () async {
      final engine = await start('async function searchResults() { '
          'console.log("Request failed at https://a.example/x?key=1"); '
          'console.log("done"); }');
      await engine.call('searchResults', []);
      expect(engine.complaint, startsWith('Request failed'));
      expect(engine.complaint, isNot(contains('key=1')));
    });

    test('there is a clock', () async {
      expect(
        await run('''
          const seen = [];
          setTimeout((a, b) => seen.push(a + b), 20, 'x', 'y');
          clearTimeout(setTimeout(() => seen.push('never'), 5));
          let ticks = 0;
          const each = setInterval(() => {
            seen.push('tick');
            if (++ticks === 2) clearInterval(each);
          }, 30);
          await new Promise((done) => setTimeout(done, 200));
          return seen;
        '''),
        ['xy', 'tick', 'tick'],
      );
    });

    test('a mistake after a while doesn\'t hold up the rest', () async {
      expect(
        await run('''
          setTimeout(() => { throw new Error('late'); }, 5);
          return new Promise((done) => setTimeout(() => done('fine'), 40));
        '''),
        'fine',
      );
    });

    test('there is a console that nothing can upset', () async {
      expect(
        await run('''
          const circle = {}; circle.self = circle;
          console.log('a', 1, null, undefined, circle, () => 1);
          console.error(new Error('b')); console.warn(); log('c');
          return 'fine';
        '''),
        'fine',
      );
    });

    test('everything can be replaced', () async {
      final engine = await start('''
        const fetch = async () => 'mine';
        function log() { return 'mine as well'; }
        async function searchResults() { return [await fetch(), log()]; }
      ''');
      expect(await engine.call('searchResults', []),
          '["mine","mine as well"]');
    });
  });
}
