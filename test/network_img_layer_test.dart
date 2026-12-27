import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/bean/card/network_img_layer.dart';

/// Loses every picture, with [error].
class _Lost extends Fake implements BaseCacheManager {
  _Lost(this.error);

  final Object error;
  int requests = 0;

  @override
  Stream<FileResponse> getFileStream(String url,
      {String? key, Map<String, String>? headers, bool withProgress = false}) {
    requests++;
    return Stream.error(error);
  }
}

void main() {
  Future<_Lost> show(WidgetTester tester, Object error) async {
    final pictures = _Lost(error);
    CachedNetworkImageProvider.defaultCacheManager = pictures;
    await tester.pumpWidget(MaterialApp(
      home: NetworkImgLayer(src: 'https://x/$error', width: 60, height: 90),
    ));
    await tester.pump();
    await tester.pump();
    return pictures;
  }

  testWidgets('a picture that got lost is asked for again', (tester) async {
    final pictures =
        await show(tester, const SocketException('No route to host'));
    expect(pictures.requests, 1);
    for (final (seconds, requests) in [(1, 2), (4, 3), (15, 4), (600, 4)]) {
      await tester.pump(Duration(seconds: seconds));
      await tester.pump();
      await tester.pump();
      expect(pictures.requests, requests, reason: 'after $seconds seconds');
    }
  });

  testWidgets('one that doesn\'t exist isn\'t', (tester) async {
    final pictures = await show(tester, HttpExceptionWithStatus(404, 'gone'));
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(pictures.requests, 1);
  });
}
