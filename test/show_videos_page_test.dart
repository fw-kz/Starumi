import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/pages/videos/show_videos_page.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';
import 'package:kazumi/repositories/download_repository.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/services/download/download_manager.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

void main() {
  late Directory directory;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    directory = await Directory.systemTemp.createTemp('starumi_videos_');
    PathProviderPlatform.instance = _Paths(directory.path);
    Hive.init(directory.path);
    await GStorage.init();
    DioFactory.apiDio.httpClientAdapter = _Nothing();
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  testWidgets('VoiceOver finds the menu of every row', (tester) async {
    final videos = _Videos();
    await tester.pumpWidget(MaterialApp(
      home: ShowVideosPage(show: _show, controller: videos),
    ));
    await tester.pumpAndSettle();
    expect(_heard(tester), isNot(contains('Delete')));

    for (final number in [2, 3]) {
      await tester.tap(find.byTooltip('More for episode $number'));
      await tester.pumpAndSettle();
      expect(_heard(tester), contains('Delete'));
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete episode $number?'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
    }
    expect(videos.deleted, [2, 3]);
  });
}

/// What reaches the phone, in order. An element that is read out as one hides
/// whatever it holds, except the menu that hangs from it.
List<String> _heard(WidgetTester tester) {
  final root = tester.binding.renderViews.first.owner!.semanticsOwner!
      .rootSemanticsNode!;
  final hanging = <Object, List<SemanticsNode>>{};
  void collect(SemanticsNode node) {
    final id = node.getSemanticsData().traversalChildIdentifier;
    if (id != null) hanging.putIfAbsent(id, () => []).add(node);
    node.visitChildren((child) {
      collect(child);
      return true;
    });
  }

  collect(root);
  final heard = <String>[];
  void listen(SemanticsNode node) {
    final data = node.getSemanticsData();
    if (data.label.isNotEmpty) heard.add(data.label);
    final children = node.hasChildren && !node.mergeAllDescendantsIntoThisNode
        ? node.debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)
        : hanging[data.traversalParentIdentifier] ?? const [];
    children.forEach(listen);
  }

  listen(root);
  return heard;
}

final _show = BangumiItem(
  id: 1,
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
  info: '',
);

/// Three videos. Time stands still in these tests, so nothing can be stored.
class _Videos extends VideosController {
  _Videos() : super(DownloadRepository(), DownloadManager()) {
    final record = DownloadRecord(1, 'A show', '', DownloadRecord.own, {
      for (final number in [1, 2, 3])
        number: DownloadEpisode(number, '', 0, DownloadStatus.completed, 1, 1,
            1, '$number.mkv', '', '', null, '', 1000, ''),
    }, DateTime(2026));
    records[record.key] = record;
  }

  final deleted = <int>[];

  @override
  Future<void> delete(ShowVideo video) async => deleted.add(video.number);
}

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _Nothing implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options,
          Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async =>
      ResponseBody.fromString('{}', 200, headers: {
        'content-type': ['application/json'],
      });

  @override
  void close({bool force = false}) {}
}
