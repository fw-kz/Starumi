import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/services/video_files.dart';
import 'package:kazumi/services/video_link.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

void main() {
  Map<String?, List<String>> pair(List<String> names) => {
        for (final video
            in VideoFiles.pair([for (final name in names) File('/tmp/$name')]))
          video.name: [
            for (final file in video.subtitles) path.basename(file.path),
          ],
      };

  test('videos come in the order of their numbers', () {
    expect(
      pair(['Show 10.mkv', 'show 2.MP4', 'notes.txt', 'Show 1.mkv']).keys,
      ['Show 1.mkv', 'show 2.MP4', 'Show 10.mkv'],
    );
  });

  group('subtitles go', () {
    test('to the video with the same name', () {
      expect(
        pair(['A 1.mkv', 'A 2.mkv', 'A 2.en.ass', 'A 2.srt', 'A 1.vtt']),
        {
          'A 1.mkv': ['A 1.vtt'],
          'A 2.mkv': ['A 2.en.ass', 'A 2.srt'],
        },
      );
    });

    test('or to the one of the same episode', () {
      expect(
        pair([
          '[Group] Show - 05 [1080p].mkv',
          '[Group] Show - 06 [1080p].mkv',
          'Show S01E06 English.srt',
        ]),
        {
          '[Group] Show - 05 [1080p].mkv': <String>[],
          '[Group] Show - 06 [1080p].mkv': ['Show S01E06 English.srt'],
        },
      );
    });

    test('or to the only one', () {
      expect(pair(['film.mp4', 'English.srt']), {
        'film.mp4': ['English.srt'],
      });
      expect(pair(['English.srt']), isEmpty);
    });
  });

  test('looks for what a computer has put into the folder', () async {
    final root = await Directory.systemTemp.createTemp('starumi_folder_');
    addTearDown(() => root.delete(recursive: true));
    final original = PathProviderPlatform.instance;
    addTearDown(() => PathProviderPlatform.instance = original);
    PathProviderPlatform.instance = _Paths(root.path);

    Future<void> put(String name, {bool copied = true}) async {
      final file = File(path.join(root.path, name));
      await file.create(recursive: true);
      if (copied) {
        await file.setLastModified(
            DateTime.now().subtract(const Duration(minutes: 1)));
      }
    }

    await put('Show/Show 1.mkv');
    await put('Show/Show 1.srt');
    await put('Show/cover.jpg');
    await put('Show 2.mkv', copied: false);
    await put('.Trash/Show 3.mkv');
    final names = [
      for (final file in await VideoFiles.inFolder()) path.basename(file.path),
    ];
    expect(names, unorderedEquals(['Show 1.mkv', 'Show 1.srt']));
  });

  test('copies that were added in the meantime are no problem', () async {
    final root = await Directory.systemTemp.createTemp('starumi_copies_');
    addTearDown(() => root.delete(recursive: true));
    final left = await File('${root.path}/left.mkv').create();
    await VideoFiles.forget([File('${root.path}/gone.mkv'), left]);
    expect(left.existsSync(), isFalse);
  });

  group('a link', () {
    test('is read with or without its beginning', () {
      String? read(String text) => VideoLink.read(text)?.toString();
      expect(read(' https://example.com/a/5.mkv\n'),
          'https://example.com/a/5.mkv');
      expect(read('192.168.1.5:8000/My show 5.mkv'),
          'http://192.168.1.5:8000/My%20show%205.mkv');
      expect(read('http://nas/5.mkv'), 'http://nas/5.mkv');
      for (final text in ['', 'hello', 'a show', 'ftp://example.com/5.mkv']) {
        expect(read(text), isNull, reason: text);
      }
    });

    test('says which episode it is', () {
      int? episode(String text) => VideoLink.episodeIn(Uri.parse(text));
      expect(episode('https://example.com/Show%20-%2007%20%5B1080p%5D.mkv'), 7);
      expect(episode('https://example.com/show/index.m3u8'), isNull);
      expect(episode('https://example.com'), isNull);
    });

    test('is tried before it is added', () async {
      final storage = await Directory.systemTemp.createTemp('starumi_links_');
      addTearDown(() => storage.delete(recursive: true));
      final original = PathProviderPlatform.instance;
      addTearDown(() => PathProviderPlatform.instance = original);
      PathProviderPlatform.instance = _Paths(storage.path);
      Hive.init(storage.path);
      await GStorage.init();
      addTearDown(Hive.close);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        final response = request.response;
        switch (request.uri.path) {
          case '/5.mkv' || '/wrong.mkv' || '/stream':
            response.headers.contentType = ContentType.parse(
                request.uri.path == '/wrong.mkv'
                    ? 'text/html'
                    : 'application/octet-stream');
            response.add([1]);
          case '/watch/5':
            response.headers.contentType = ContentType.html;
            response.write('<html>');
          default:
            response.statusCode = 404;
        }
        await response.close();
      });
      Future<LinkCheck> check(String place, {int? port}) =>
          VideoLink.check(Uri.parse(
              'http://127.0.0.1:${port ?? server.port}$place'));
      expect(await check('/5.mkv'), LinkCheck.fine);
      expect(await check('/stream'), LinkCheck.fine);
      expect(await check('/wrong.mkv'), LinkCheck.fine);
      expect(await check('/watch/5'), LinkCheck.webPage);
      expect(await check('/gone.mkv'), LinkCheck.unreachable);
      expect(await check('/5.mkv', port: 1), LinkCheck.unreachable);
    });
  });
}

class _Paths extends PathProviderPlatform {
  _Paths(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}
