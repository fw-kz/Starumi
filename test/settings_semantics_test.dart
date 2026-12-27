import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/bean/widget/app_tab_bar.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

void main() {
  late Directory directory;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    directory = await Directory.systemTemp.createTemp('starumi_settings_');
    PathProviderPlatform.instance = _TestPaths(directory.path);
    Hive.init(directory.path);
    await GStorage.init();
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  testWidgets('VoiceOver reads each settings row on its own', (tester) async {
    var opened = 0;
    await tester.pumpWidget(MaterialApp(
      home: Material(
        child: SettingsSection(
          title: const Text('Your own cloud storage'),
          bottomInfo: const Text('Through a server that you choose.'),
          tiles: [
            SettingsTile(
              title: const Text('WebDAV'),
              value: const Text('Not set up'),
              onPressed: (_) => opened++,
            ),
          ],
        ),
      ),
    ));

    expect(find.bySemanticsLabel('Your own cloud storage'), findsOneWidget);
    expect(find.bySemanticsLabel('WebDAV\nNot set up'), findsOneWidget);
    expect(find.bySemanticsLabel('Through a server that you choose.'),
        findsOneWidget);
    tester.semantics.tap(find.semantics.byLabel('WebDAV\nNot set up'));
    expect(opened, 1);
  });

  testWidgets('VoiceOver moves a slider by its name', (tester) async {
    var speed = 1.0;
    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(
        builder: (context, setState) => Material(
          child: SettingsSection(
            tiles: [
              SettingsSliderTile(
                title: const Text('Default speed'),
                value: speed,
                valueLabel: '${speed}x',
                min: 0,
                max: 2,
                divisions: 4,
                onChanged: (value) => setState(() => speed = value),
              ),
            ],
          ),
        ),
      ),
    ));
    final slider = find.semantics.byLabel('Default speed\n1.0x');
    expect(slider, containsSemantics(isSlider: true, value: '50%'));
    tester.semantics.increase(slider);
    await tester.pump();
    expect(speed, 1.5);
  });

  testWidgets('VoiceOver finds the tabs of the system bar while it shows',
      (tester) async {
    final model = TabBarModel.instance;
    final page = Object();
    final chosen = <Object>[];
    model
      ..onSelected = chosen.add
      ..onSearch = () => chosen.add('Search');
    addTearDown(() => model
      ..want(page, false)
      ..index = 0
      ..onSelected = null
      ..onSearch = null);
    var touched = 0;
    await tester.pumpWidget(MaterialApp(
      home: Stack(children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => touched++,
          ),
        ),
        const Positioned(left: 0, right: 0, bottom: 0, child: SpokenTabBar()),
      ]),
    ));
    expect(find.bySemanticsLabel('Library'), findsNothing);

    model
      ..index = 1
      ..want(page, true);
    await tester.pump();
    for (final label in ['Discover', 'Library', 'Settings', 'Search']) {
      expect(find.bySemanticsLabel(label), findsOneWidget);
      tester.semantics.tap(find.semantics.byLabel(label));
    }
    expect(chosen, [0, 1, 2, 'Search']);
    expect(tester.getSemantics(find.bySemanticsLabel('Library')),
        containsSemantics(isButton: true, isSelected: true));

    // Fingers are for the bar itself.
    await tester.tap(find.bySemanticsLabel('Settings'), warnIfMissed: false);
    expect(chosen, hasLength(4));
    expect(touched, 1);
  });

  testWidgets('the tab bar follows a change between light and dark',
      (tester) async {
    final model = TabBarModel.instance;
    var told = 0;
    void listen() => told++;
    model.addListener(listen);
    addTearDown(() => model.removeListener(listen));
    Widget app(ThemeMode mode) => MaterialApp(
          theme: ThemeData.light(),
          darkTheme: ThemeData.dark(),
          themeMode: mode,
          builder: (_, child) => TabBarHost(child: child!),
          home: const SizedBox(),
        );

    await tester.pumpWidget(app(ThemeMode.dark));
    await tester.pumpAndSettle();
    expect(model.dark, isTrue);
    // No page wants the bar yet.
    expect(find.bySemanticsLabel('Library'), findsNothing);
    final page = Object();
    addTearDown(() => model.want(page, false));
    model.want(page, true);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Library'), findsOneWidget);
    told = 0;
    await tester.pumpWidget(app(ThemeMode.light));
    await tester.pumpAndSettle();
    expect(model.dark, isFalse);
    expect(told, greaterThan(0));
  });
}

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.path);
  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}
