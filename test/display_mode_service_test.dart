import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/platform/display_mode_service.dart';

void main() {
  const upright = Size(1290, 2796);
  const onItsSide = Size(2796, 1290);
  const wide = [
    'DeviceOrientation.landscapeLeft',
    'DeviceOrientation.landscapeRight',
  ];
  const tall = ['DeviceOrientation.portraitUp'];
  const any = <String>[];
  const phone = MethodChannel('starumi/system');

  // One test, because the service puts its requests in a line that goes on
  // from test to test, and time doesn't.
  testWidgets('the app comes back the way it was before full screen',
      (tester) async {
    addTearDown(tester.view.reset);
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      messenger.setMockMethodCallHandler(phone, null);
    });
    final asked = <Object?>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setPreferredOrientations') {
        asked.add(call.arguments);
      }
      return null;
    });
    // Set while the phone itself is held sideways.
    Completer<void>? sideways;
    messenger.setMockMethodCallHandler(phone, (call) async {
      if (call.method == 'heldUpright') await sideways?.future;
      return null;
    });
    await tester.pumpWidget(const SizedBox());

    Future<void> fullScreen(bool on) async {
      await DisplayModeService.applyVideoFullscreen(on);
      // The phone turns the window with it.
      if (asked.lastOrNull case final List<Object?> way when way.isNotEmpty) {
        tester.view.physicalSize = way.length == 1 ? upright : onItsSide;
      }
      await tester.pump();
    }

    Future<List<Object?>> later() async {
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      final all = asked.toList();
      asked.clear();
      return all;
    }

    // Upright again by itself, and after that it follows the phone.
    tester.view.physicalSize = upright;
    await fullScreen(true);
    await fullScreen(false);
    expect(asked, [wide, tall]);
    expect(await later(), [wide, tall, any]);

    // Leaving the player while it turns doesn't get in the way.
    await fullScreen(true);
    await fullScreen(false);
    await fullScreen(false);
    expect(asked, [wide, tall]);
    expect(await later(), [wide, tall, any]);

    // Neither does another go at full screen.
    await fullScreen(true);
    await fullScreen(false);
    await fullScreen(true);
    expect(await later(), [wide, tall, wide]);
    await fullScreen(false);
    expect(await later(), [tall, any]);

    // Not even when the window hasn't turned yet.
    await fullScreen(true);
    await fullScreen(false);
    tester.view.physicalSize = onItsSide;
    await fullScreen(true);
    expect(await later(), [wide, tall, wide]);
    await fullScreen(false);
    expect(await later(), [tall, any]);

    // Held sideways, the phone would turn it straight back.
    sideways = Completer();
    await fullScreen(true);
    await fullScreen(false);
    expect(await later(), [wide, tall]);
    sideways.complete();
    expect(await later(), [any]);

    // It can go back into full screen from there.
    sideways = Completer();
    await fullScreen(true);
    await fullScreen(false);
    expect(await later(), [wide, tall]);
    await fullScreen(true);
    sideways.complete();
    expect(await later(), [wide]);
    await fullScreen(false);
    expect(await later(), [tall, any]);

    // A phone that was on its side before stays so.
    tester.view.physicalSize = onItsSide;
    await fullScreen(true);
    await fullScreen(false);
    expect(await later(), [wide, any]);
  });
}
