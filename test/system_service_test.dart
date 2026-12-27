import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/bean/settings/theme_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('what iOS opens over the app follows the mode chosen in the app',
      () async {
    const channel = MethodChannel('starumi/system');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final told = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setAppearance') told.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final themes = ThemeProvider();
    themes.setThemeMode(ThemeMode.dark, notify: false);
    themes.setThemeMode(ThemeMode.light);
    themes.setThemeMode(ThemeMode.system);
    await Future<void>.delayed(Duration.zero);

    expect(told, ['dark', 'light', 'system']);
  });
}
