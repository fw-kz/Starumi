import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/pages/popular/discover_controller.dart';
import 'package:kazumi/pages/popular/discover_store.dart';
import 'package:kazumi/request/clients/anilist_client.dart';
import 'package:kazumi/request/core/network_exception.dart';

typedef _Reply = ResponseBody Function(String body);

/// Answers with the next of [replies], and with the last one from then on.
class _AniList implements HttpClientAdapter {
  _AniList(this.replies);

  List<_Reply> replies;
  int requests = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final reply = replies[requests.clamp(0, replies.length - 1)];
    requests++;
    return reply('${options.data}');
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _lost(String _) => throw const SocketException('No route to host');

ResponseBody _status(int code, [Map<String, List<String>> headers = const {}]) =>
    ResponseBody.fromString('{"data":null}', code, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      ...headers,
    });

/// Every list holds one show with the given id.
_Reply _shows(int id) => (body) => ResponseBody.fromString(
      '{"data":{${[
        for (var i = 0; i < 4; i++)
          '"p$i":{"media":[{"id":$id,"title":{"english":"Show $id"}}]}',
      ].join(',')}}}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

AniListClient _client(_AniList server) {
  final dio = Dio()..httpClientAdapter = server;
  return AniListClient(
    dio: () => dio,
    pauses: const [Duration(milliseconds: 1), Duration(milliseconds: 1)],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('asking AniList', () {
    test('one lost request is asked again and nobody notices', () async {
      final server = _AniList([_lost, (_) => _status(503), _shows(1)]);
      final data = await _client(server).query('q');
      expect(data['p0'], isNotNull);
      expect(server.requests, 3);
    });

    test('gives up after a few goes, and a new question starts again',
        () async {
      final server = _AniList([_lost]);
      final client = _client(server);
      await expectLater(client.query('q'), throwsA(isA<NetworkException>()));
      expect(server.requests, 3);
      server.replies = [_shows(1)];
      expect(await client.query('q'), isNotEmpty);
    });

    test('a question AniList turns down is not repeated', () async {
      final server = _AniList([(_) => _status(400)]);
      await expectLater(
          _client(server).query('q'), throwsA(isA<NetworkException>()));
      expect(server.requests, 1);
    });

    test('leaves AniList alone while it wants no more requests', () async {
      final server = _AniList([
        (_) => _status(429, {
              'retry-after': ['30'],
            }),
      ]);
      final client = _client(server);
      final busy = throwsA(isA<NetworkException>()
          .having((e) => e.statusCode, 'statusCode', 429));
      await expectLater(client.query('a'), busy);
      await expectLater(client.query('b'), busy);
      expect(server.requests, 1);
      expect(client.isBusy, isTrue);
      expect(client.rest.inSeconds, inInclusiveRange(28, 31));
    });

    test('waits a sensible time whatever the headers say', () {
      final now = DateTime.fromMillisecondsSinceEpoch(1000000 * 1000);
      int wait(Map<String, List<String>> headers) =>
          AniListClient.freeAgain(Headers.fromMap(headers), now)
              .difference(now)
              .inSeconds;
      expect(wait({}), 60);
      expect(wait({'x-ratelimit-reset': ['1000020']}), 20);
      expect(wait({'x-ratelimit-reset': ['1']}), 1);
      expect(wait({'retry-after': ['86400']}), 90);
    });

    test('the same question soon after needs no request', () async {
      final server = _AniList([_shows(1)]);
      final client = _client(server);
      await Future.wait([client.query('q'), client.query('q')]);
      await client.query('q');
      expect(server.requests, 1);
      await client.query('q', {'page': 2});
      expect(server.requests, 2);
    });

    test('waits longer each time it fails in a row', () async {
      final client = _client(_AniList([_lost]));
      final rests = <Duration>[];
      for (var i = 0; i < 3; i++) {
        await expectLater(client.query('$i'), throwsException);
        rests.add(client.rest);
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      expect(rests, [
        const Duration(seconds: 5),
        const Duration(seconds: 10),
        const Duration(seconds: 20),
      ]);
    });
  });

  group('Discover', () {
    late Directory folder;
    setUp(() async => folder = await Directory.systemTemp.createTemp('store'));
    tearDown(() => folder.delete(recursive: true));

    /// Opens Discover the way the app does, on what the phone has kept.
    Future<DiscoverController> open(_AniList server) async {
      AniListClient.instance = _client(server);
      final store = DiscoverStore.at(folder);
      await store.prepare(DiscoverController.opening);
      final controller = DiscoverController(store);
      addTearDown(controller.dispose);
      return controller;
    }

    Future<void> keep(int id, Duration age) => DiscoverStore.at(folder).write(
          DiscoverController.opening[1],
          KeptList([
            {
              'id': id,
              'title': {'english': 'Show $id'},
            },
          ], DateTime.now().subtract(age)),
        );

    List<int>? first(DiscoverController controller) => controller
        .showsOf(controller.rows.first)
        .items
        ?.map((item) => item.id)
        .toList();

    test('opens with the shows from last time and no request', () async {
      await keep(7, const Duration(minutes: 20));
      final server = _AniList([_lost]);
      final controller = await open(server);
      expect(first(controller), [7]);
      expect(controller.featured.single.id, 7);
      await controller.ensure(controller.rows.first);
      expect(server.requests, 0);
    });

    test('replaces old shows without taking them away first', () async {
      await keep(7, const Duration(days: 1));
      final controller = await open(_AniList([_shows(8)]));
      final seen = <List<int>?>[first(controller)];
      controller.addListener(() => seen.add(first(controller)));
      await controller.ensure(controller.rows.first);
      expect(seen.first, [7]);
      expect(seen.last, [8]);
      expect(seen, isNot(contains(null)));
      // And the next time it opens with the new ones.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(first(await open(_AniList([_lost]))), [8]);
    });

    test('keeps old shows up when there is no connection', () async {
      await keep(7, const Duration(days: 1));
      final controller = await open(_AniList([_lost]));
      await controller.ensure(controller.rows.first);
      expect(first(controller), [7]);
      expect(controller.failed, isFalse);
    });

    test('says so when there is nothing to show, then gets over it', () async {
      final server = _AniList([_lost]);
      final controller = await open(server);
      await controller.ensure(controller.rows.first);
      expect(controller.failed, isTrue);
      server.replies = [_shows(9)];
      var blank = false;
      controller.addListener(() => blank |= !controller.failed &&
          first(controller) == null);
      controller.refreshIfOld();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(first(controller), [9]);
      expect(controller.failed, isFalse);
      expect(blank, isFalse, reason: 'the message stays until there are shows');
    });

    test('a file that can\'t be read counts as none', () async {
      final store = DiscoverStore.at(folder);
      final name = DiscoverController.opening[1];
      await store.write(name, KeptList(const [], DateTime.now()));
      File('${folder.path}/discover/$name.json').writeAsStringSync('{"at":');
      expect(await store.read(name), isNull);
    });
  });

  tearDownAll(() => AniListClient.instance = AniListClient());
}
