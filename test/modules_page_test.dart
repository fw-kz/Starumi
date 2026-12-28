import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/navigation.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/pages/modules/modules_module.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'support/fake_modules.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.root);

  final String root;

  @override
  Future<String?> getApplicationSupportPath() async => root;
}

void main() {
  late Directory root;
  late FakeSite site;
  late FakeServer server;
  late ModulesController modules;

  // The pages wear the accent colour from the settings.
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = await Directory.systemTemp.createTemp('starumi_modules_');
    PathProviderPlatform.instance = _Paths(root.path);
    Hive.init(root.path);
    await GStorage.init();
  });

  tearDownAll(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  setUp(() {
    server = FakeServer()
      ..add(moduleFile('One'))
      ..add(moduleFile('Two', more: {'language': '', 'quality': null}))
      ..files['https://example.com/list.json'] = {
        'name': 'Good ones',
        'author': 'Somebody',
        'modules': [
          {'name': 'One', 'description': 'In English', 'url': 'One.json'},
          {'name': 'Gone', 'url': 'Gone.json'},
          {'name': 'Two', 'url': 'Two.json'},
        ],
      };
    modules = ModulesController(
      store: FakeStore(),
      server: server,
      startScript:
          FakeSites({'One': site = FakeSite(), 'Two': FakeSite()}).start,
      rest: Duration.zero,
      detailsOf: (_, {total}) async => const [],
    );
  });

  Future<void> open(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(430, 932)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ModularApp(
      key: UniqueKey(),
      module: createModule(
        register: (c) => c
          ..addSingleton<ModulesController>(() => modules)
          ..route(
            '/',
            child: (context, _) => Scaffold(
              body: TextButton(
                onPressed: () => context.pushNamed('/settings/modules/'),
                child: const Text('Settings'),
              ),
            ),
          )
          ..module(createModule(
            path: '/settings',
            register: (c) => c..module(modulesModule),
          )),
      ),
      navigatorKey: rootNavigatorKey,
      navigatorObservers: [KazumiDialog.observer],
      child: Builder(
        builder: (context) => MaterialApp.router(
            routerConfig: ModularApp.routerConfigOf(context)),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  /// From the page of modules to what is at [link].
  Future<void> openLink(WidgetTester tester, String link) async {
    await tap(tester, 'Add a module');
    await tester.enterText(find.byType(TextField), link);
    await tester.pumpAndSettle();
    await tap(tester, 'Continue');
  }

  testWidgets('a module is looked at and added', (tester) async {
    await open(tester);
    expect(find.text('No modules yet'), findsOneWidget);
    await openLink(tester, 'example.com/nothing.json');
    expect(find.text('There is nothing at this address'), findsOneWidget);

    // The link that opens it in another app will do as well.
    await tester.enterText(find.byType(TextField),
        'sora://module?url=https://example.com/One.json');
    await tester.pumpAndSettle();
    await tap(tester, 'Continue');
    for (final fact in [
      'site.example', 'English (SUB)', '1080p', 'Somebody', '1.0', //
    ]) {
      expect(find.text(fact), findsOneWidget, reason: fact);
    }
    expect(find.textContaining('A module is a small program'), findsOneWidget);
    // Nothing is added before somebody has said yes to all of it.
    expect(modules.modules, isEmpty);

    await tap(tester, 'Add module');
    expect(modules.modules.single.name, 'One');
    expect(find.text('No modules yet'), findsNothing);
    expect(find.text('On'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));

    // The same once more takes its place.
    await openLink(tester, 'https://example.com/One.json');
    await tap(tester, 'Replace module');
    expect(modules.modules, hasLength(1));
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('something else isn\'t taken for a module', (tester) async {
    server
      ..files['https://example.com/other.json'] = {'type': 'something'}
      ..add(moduleFile('Broken'));
    await open(tester);
    await openLink(tester, 'https://example.com/other.json');
    expect(find.text('This isn\'t a module for Starumi'), findsOneWidget);
    for (final (text, problem) in [
      ('what is this', 'starts with https://'),
      ('https://example.com/Broken.json', 'can\'t be run'),
    ]) {
      await tester.enterText(find.byType(TextField), text);
      await tester.pumpAndSettle();
      await tap(tester, 'Continue');
      expect(find.textContaining(problem), findsOneWidget);
    }
    expect(modules.modules, isEmpty);
  });

  testWidgets('the page of a module tests, updates and deletes it',
      (tester) async {
    await modules.add(foundModule('One'));
    server.add(moduleFile('One', version: '1.1'));
    await open(tester);
    expect(find.text('Update'), findsOneWidget);
    await tap(tester, 'One');
    expect(find.text('site.example'), findsOneWidget);
    expect(find.text('example.com'), findsOneWidget);
    await tap(tester, 'Update to 1.1');
    expect(find.text('1.1'), findsOneWidget);
    expect(find.textContaining('Update to'), findsNothing);

    await tap(tester, 'Test it');
    expect(find.textContaining('It works, and has 3 episodes'), findsOneWidget);
    site.isOff = true;
    await tap(tester, 'Test it');
    expect(find.text('It finds no shows. The site is off.'), findsOneWidget);

    await tap(tester, 'Use this module');
    expect(modules.canPlay, isFalse);

    await tap(tester, 'Delete module');
    await tap(tester, 'Cancel');
    expect(modules.modules, hasLength(1));
    await tap(tester, 'Delete module');
    await tap(tester, 'Delete');
    expect(modules.modules, isEmpty);
    expect(find.text('No modules yet'), findsOneWidget);
  });

  testWidgets('a module can say less about itself', (tester) async {
    await modules.add(foundModule('Two'));
    server.add(moduleFile('Two', more: {'language': '', 'quality': null}));
    await open(tester);
    await openLink(tester, 'https://example.com/Two.json');
    expect(find.text('Language'), findsNothing);
    expect(find.text('Quality'), findsNothing);
    expect(find.text('Made by'), findsOneWidget);
  });

  testWidgets('a list of modules leads to each of them', (tester) async {
    await open(tester);
    await openLink(tester, 'https://example.com/list.json');
    expect(find.text('Kept by Somebody.'), findsOneWidget);
    expect(find.text('In English'), findsOneWidget);
    await tap(tester, 'Two');
    expect(find.text('Add module'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Close').last);
    await tester.pumpAndSettle();

    expect(find.text('Lists of modules'), findsOneWidget);
    await tap(tester, 'Good ones');
    // One of the files has gone.
    await tap(tester, 'Gone');
    expect(find.text('There is nothing at this address'), findsOneWidget);
    await tap(tester, 'Remove this list');
    expect(modules.repositories, isEmpty);
    expect(find.text('No modules yet'), findsOneWidget);
  });

  testWidgets('all of a list can be added at once', (tester) async {
    await open(tester);
    await openLink(tester, 'https://example.com/list.json');
    await tap(tester, 'Add all');
    // One of the files has gone, which leaves nothing for the button to do.
    expect(find.text('Couldn\'t add Gone. There is nothing at this address'),
        findsOneWidget);
    expect(find.text('Added'), findsNWidgets(2));
    expect(find.text('Add all'), findsNothing);
    expect(modules.modules.map((module) => module.name), ['One', 'Two']);
    await tester.tap(find.bySemanticsLabel('Close').last);
    await tester.pumpAndSettle();
    expect(find.text('On'), findsNWidgets(2));
  });
}
