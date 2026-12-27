import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/bean/widget/load_failed_view.dart';
import 'package:kazumi/request/clients/anilist_client.dart';
import 'package:kazumi/services/network/metered_network_service.dart';

void main() {
  setUp(() => AniListClient.instance = AniListClient());

  testWidgets('blames the phone only when it has no connection',
      (tester) async {
    late MockStreamHandlerEventSink phone;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity'),
      (_) async => ['wifi'],
    );
    messenger.setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
      MockStreamHandler.inline(onListen: (_, events) {
        phone = events;
      }),
    );
    await MeteredNetworkService.refresh();

    var goes = 0;
    await tester.pumpWidget(MaterialApp(
      home: LoadFailedView(
          title: 'Couldn\'t load shows', onRetry: () => goes++),
    ));
    expect(find.text('Couldn\'t load shows'), findsOneWidget);
    expect(find.textContaining('isn\'t answering'), findsOneWidget);
    expect(find.textContaining('nternet'), findsNothing);

    // iOS says so for a moment each time the app comes to the front.
    phone.success(['none']);
    await tester.pump(const Duration(milliseconds: 300));
    phone.success(['wifi']);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Couldn\'t load shows'), findsOneWidget);

    phone.success(['none']);
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump();
    expect(find.text('You\'re offline'), findsOneWidget);

    goes = 0;
    phone.success(['mobile']);
    await tester.pump();
    await tester.pump();
    expect(goes, 1, reason: 'It is back online, so it asks at once.');
    expect(find.text('Couldn\'t load shows'), findsOneWidget);
  });

  testWidgets('asks again by itself, and stops when it is gone',
      (tester) async {
    var goes = 0;
    await tester.pumpWidget(MaterialApp(
      home: LoadFailedView(title: 'Couldn\'t search', onRetry: () => goes++),
    ));
    await tester.pump(const Duration(seconds: 6));
    expect(goes, 1);
    await tester.pump(const Duration(seconds: 6));
    expect(goes, 2);
    await tester.tap(find.text('Try again'));
    expect(goes, 3);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 5));
    expect(goes, 3);
  });

  testWidgets('leaves that to pages that do it themselves', (tester) async {
    var goes = 0;
    await tester.pumpWidget(MaterialApp(
      home: LoadFailedView(
        title: 'Couldn\'t load shows',
        onRetry: () => goes++,
        retriesItself: false,
      ),
    ));
    await tester.pump(const Duration(minutes: 5));
    expect(goes, 0);
  });
}
