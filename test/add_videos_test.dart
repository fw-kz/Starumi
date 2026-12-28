import 'dart:io';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/widget/number_stepper.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/pages/videos/add_videos_sheet.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';
import 'package:kazumi/repositories/download_repository.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/services/download/download_manager.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'support/fake_modules.dart';

void main() {
  late Directory root;
  late _Picker picker;
  late _Server server;
  late _Videos videos;
  final modules = ModulesController(
      openStore: FakeDisk().open,
      credentials: FakeCredentials(),
      listings: FakeListings());
  /// What the sheet has returned. Null while it is open.
  List<int>? added;
  var showId = 0;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = await Directory.systemTemp.createTemp('starumi_add_');
    PathProviderPlatform.instance = _Paths(root.path);
    await Directory(path.join(root.path, 'Documents')).create();
    Hive.init(root.path);
    await GStorage.init();
    DioFactory.apiDio.httpClientAdapter = _Server(const {
      'content-type': 'application/json',
    }, '{"episodes": {"4": {"title": {"en": "The Land Where Souls Rest"}}}}');
    await modules.init();
  });

  setUp(() {
    FilePicker.platform = picker = _Picker();
    DioFactory.downloadDio.httpClientAdapter =
        server = _Server({'content-type': 'video/mp4'}, 'v');
    videos = _Videos();
    // What is known about a show is kept, and with it the time of the test
    // that asked for it.
    showId++;
    added = null;
  });

  tearDownAll(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  Future<void> open(WidgetTester tester, {int? episode}) async {
    tester.view
      ..physicalSize = const Size(400, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => added = await showAddVideos(context,
              show: _show(showId),
              videos: videos,
              modules: modules,
              episode: episode),
          child: const Text('Open'),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, List<String> names) async {
    picker.chosen = names;
    await tester.tap(find.text('Choose from Files'));
    await tester.pumpAndSettle();
  }

  /// Stops looking into the folder.
  Future<void> leave(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox());

  bool canAdd(WidgetTester tester) =>
      tester.widget<FilledButton>(find.byType(FilledButton).last).onPressed !=
      null;

  List<int> steppers(WidgetTester tester) => [
        for (final stepper
            in tester.widgetList<NumberStepper>(find.byType(NumberStepper)))
          stepper.value,
      ];

  testWidgets('one file is the episode it was asked for', (tester) async {
    await open(tester, episode: 4);
    expect(find.text('Add episode 4'), findsOneWidget);
    await choose(tester, ['Something else 12.mkv', 'Something else 12.srt']);
    expect(added, [4]);
    final video = videos.files[4]!;
    expect(video.file, 'Something else 12.mkv');
    expect(video.name, 'The Land Where Souls Rest');
    expect(video.subtitles, ['Something else 12.srt']);
    await leave(tester);
  });

  testWidgets('several files ask which episodes they are', (tester) async {
    await open(tester);
    await choose(tester, ['Show - 05.mkv', 'Show - 04.mkv']);
    expect(find.text('Which episodes?'), findsOneWidget);
    expect(steppers(tester), [4, 5]);
    expect(find.text('Episode 4 · The Land Where Souls Rest'), findsOneWidget);
    expect(videos.files, isEmpty);

    // Nothing is added while two of them are the same.
    await tester.tapAt(
        tester.getCenter(find.byType(NumberStepper).first) + const Offset(24, 0));
    await tester.pump();
    expect(steppers(tester), [5, 5]);
    expect(find.text('Two videos can\'t be the same episode'), findsNWidgets(2));
    expect(canAdd(tester), isFalse);

    await tester.tap(find.text('Count from 1'));
    await tester.pump();
    expect(steppers(tester), [1, 2]);
    expect(find.text('Count from 1'), findsNothing);
    await tester.tap(find.text('Add 2 videos'));
    await tester.pumpAndSettle();
    expect(videos.files.map((episode, video) => MapEntry(episode, video.file)),
        {1: 'Show - 04.mkv', 2: 'Show - 05.mkv'});
    expect(added, [1, 2]);
    await leave(tester);
  });

  testWidgets('a file that can\'t be added says why', (tester) async {
    await open(tester);
    await choose(tester, ['notes.txt']);
    expect(find.text('Starumi can\'t play this kind of file'), findsOneWidget);
    await choose(tester, ['Show 1.ass']);
    expect(find.text('Choose the video together with its subtitles'),
        findsOneWidget);
    await choose(tester, []);
    expect(find.text('Choose the video together with its subtitles'),
        findsNothing);

    videos.fails = true;
    await choose(tester, ['Show 1.mkv']);
    await tester.tap(find.text('Add video'));
    await tester.pumpAndSettle();
    expect(find.text('Couldn\'t add the video. Try again'), findsOneWidget);
    expect(find.text('Choose from Files'), findsOneWidget);
    expect(added, isNull);
    await leave(tester);
  });

  testWidgets('a link is checked before it is added', (tester) async {
    await open(tester);
    await tester.tap(find.text('Use a link'));
    await tester.pumpAndSettle();
    expect(canAdd(tester), isFalse);
    // The first episode without a video, until the address says which it is.
    expect(find.text('Episode 1'), findsOneWidget);

    Future<void> add(String address) async {
      await tester.enterText(find.byType(TextField), address);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add video'));
      await tester.pumpAndSettle();
    }

    await add('nonsense');
    expect(find.text('Enter an address that starts with https://'),
        findsOneWidget);

    server.headers = {'content-type': 'text/html; charset=utf-8'};
    await add('https://example.com/watch/7');
    expect(find.text('This is a web page. Use the address of the video itself'),
        findsOneWidget);

    server.answers = false;
    await add('192.168.1.20/Show%20-%2007.mkv');
    expect(find.text('Episode 7'), findsOneWidget);
    expect(find.text('This address doesn\'t answer at the moment'),
        findsOneWidget);
    expect(videos.links, isEmpty);
    await tester.tap(find.text('Add anyway'));
    await tester.pumpAndSettle();
    expect(videos.links, {7: 'http://192.168.1.20/Show%20-%2007.mkv'});
    expect(added, [7]);
    await leave(tester);
  });

  testWidgets('what a computer has copied is offered', (tester) async {
    await open(tester, episode: 4);
    await tester.tap(find.text('From a computer'));
    await tester.pumpAndSettle();
    expect(find.byType(FilledButton), findsNothing);

    final file = File(path.join(root.path, 'Documents', 'Show 4.mkv'));
    await tester.runAsync(() async {
      await file.create();
      await file.setLastModified(DateTime(2026));
    });
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(seconds: 1));
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add 1 video'));
    await tester.pumpAndSettle();
    expect(videos.files[4]?.file, 'Show 4.mkv');
    expect(added, [4]);
    await leave(tester);
  });
}

/// A TV show of 12 episodes.
BangumiItem _show(int id) => BangumiItem(
      id: id,
      type: 2,
      name: 'A show',
      nameCn: '',
      summary: '',
      airDate: '',
      airWeekday: 0,
      rank: 0,
      images: {},
      tags: [],
      alias: [],
      ratingScore: 0,
      votes: 0,
      votesCount: [],
      info: '12 episodes',
    );

/// Keeps in mind what was added. Time stands still in these tests, so nothing
/// can be stored.
class _Videos extends VideosController {
  _Videos() : super(DownloadRepository(), DownloadManager());

  final files = <int, ({String file, String name, List<String> subtitles})>{};
  final links = <int, String>{};
  bool fails = false;

  @override
  Future<void> addFile(BangumiItem show, int episode, File file,
      {String name = '', List<File> subtitles = const []}) async {
    if (fails) throw const FileSystemException('No space left on device');
    files[episode] = (
      file: path.basename(file.path),
      name: name,
      subtitles: [for (final file in subtitles) path.basename(file.path)],
    );
  }

  @override
  Future<void> addLink(BangumiItem show, int episode, Uri address,
          {String name = ''}) async =>
      links[episode] = '$address';
}

class _Picker extends FilePicker {
  List<String> chosen = [];

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async =>
      chosen.isEmpty
          ? null
          : FilePickerResult([
              for (final name in chosen)
                PlatformFile(name: name, size: 1, path: '/tmp/picked/$name'),
            ]);
}

class _Server implements HttpClientAdapter {
  _Server(this.headers, this.body);

  Map<String, String> headers;
  final String body;
  bool answers = true;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    if (!answers) {
      throw DioException.connectionError(
          requestOptions: options, reason: 'unreachable');
    }
    return ResponseBody.fromString(body, 200, headers: {
      for (final MapEntry(:key, :value) in headers.entries) key: [value],
    });
  }

  @override
  void close({bool force = false}) {}
}

class _Paths extends PathProviderPlatform {
  _Paths(this.root);

  final String root;

  @override
  Future<String?> getApplicationSupportPath() async => root;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      path.join(root, 'Documents');

  @override
  Future<String?> getTemporaryPath() async => root;
}
