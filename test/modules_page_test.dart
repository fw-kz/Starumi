import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/navigation.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/pages/modules/modules_module.dart';
import 'package:kazumi/services/modules/module_trust.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'support/fake_jellyfin.dart';
import 'support/fake_modules.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.root);

  final String root;

  @override
  Future<String?> getApplicationSupportPath() async => root;
}

void main() {
  late Directory root;
  late FakeDisk disk;
  late FakeCredentials credentials;
  late JellyfinLibrary library;
  late LibraryServer server;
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

  setUp(() async {
    server = LibraryServer(library = JellyfinLibrary());
    // The files of the guide, the way GitHub hands them out.
    for (final name in ['jellyfin', 'repository']) {
      server.files['https://example.com/$name.json'] = exampleFile(name);
    }
    modules = ModulesController(
      openStore: (disk = FakeDisk()).open,
      credentials: credentials = FakeCredentials(),
      http: server,
      listings: FakeListings(),
      detailsOf: (_, {total}) async => const [],
    );
    await modules.init();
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

  Future<void> signIn(WidgetTester tester, {required String key}) async {
    for (final (i, text)
        in ['https://jellyfin.example/web/#/home', key].indexed) {
      await tester.enterText(find.byType(TextField).at(i), text);
    }
    await tester.pumpAndSettle();
    await tap(tester, 'Sign in');
  }

  testWidgets('a module is looked at, signed in to and added', (tester) async {
    await open(tester);
    expect(find.text('No modules yet'), findsOneWidget);
    await openLink(tester, 'example.com/nothing.json');
    expect(find.text('There is nothing at this address.'), findsOneWidget);

    await tester.enterText(
        find.byType(TextField), 'https://example.com/jellyfin.json');
    await tester.pumpAndSettle();
    await tap(tester, 'Continue');
    expect(find.text('Your own server'), findsOneWidget);
    expect(find.text('Server address, API key'), findsOneWidget);
    // Nothing is added before somebody has said yes to all of it.
    expect(modules.modules, isEmpty);

    await tap(tester, 'Continue');
    // The module says where to find the key, until something is wrong.
    expect(find.textContaining('under API Keys'), findsOneWidget);
    await signIn(tester, key: 'wrong');
    expect(find.text('The server rejected the sign-in details.'),
        findsOneWidget);
    expect(modules.modules, isEmpty);

    await signIn(tester, key: 'secret-token');
    expect(modules.modules.single.isReady, isTrue);
    expect(find.text('No modules yet'), findsNothing);
    expect(find.text('On'), findsOneWidget);
    expect(disk.text, isNot(contains('secret-token')));
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('the keyboard leads from the address to the key and signs in',
      (tester) async {
    await open(tester);
    await openLink(tester, 'https://example.com/jellyfin.json');
    await tap(tester, 'Continue');
    await tester.showKeyboard(find.byType(TextField).first);
    tester.testTextInput.enterText('https://jellyfin.example');
    // Not to a button of the pages before, which are still there behind it.
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    tester.testTextInput.enterText('secret-token');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(modules.modules.single.isReady, isTrue);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('people decide about a server that isn\'t safe', (tester) async {
    server.doubt = const ModuleDoubt('jellyfin.example doesn\'t use https.',
        'jellyfin.example', ModuleTrust.plain('jellyfin.example:80'));
    await open(tester);
    await openLink(tester, 'https://example.com/jellyfin.json');
    await tap(tester, 'Continue');
    await signIn(tester, key: 'secret-token');
    expect(find.text('Connect without encryption?'), findsOneWidget);
    await tap(tester, 'Cancel');
    expect(find.text('jellyfin.example doesn\'t use https.'), findsOneWidget);
    expect(modules.modules, isEmpty);

    await tap(tester, 'Sign in');
    await tap(tester, 'Connect');
    expect(modules.modules.single.isReady, isTrue);
    await tester.pumpAndSettle(const Duration(seconds: 5));
    await tap(tester, 'Jellyfin');
    expect(find.textContaining('isn\'t encrypted'), findsOneWidget);
    // It isn't asked again.
    await tap(tester, 'Test it');
    expect(find.textContaining('It works'), findsOneWidget);
  });

  testWidgets('the page of a module tests, signs in and deletes it',
      (tester) async {
    await open(tester);
    await openLink(tester, 'https://example.com/jellyfin.json');
    await tap(tester, 'Continue');
    await signIn(tester, key: 'secret-token');
    await tester.pumpAndSettle(const Duration(seconds: 5));

    await tap(tester, 'Jellyfin');
    expect(find.text('jellyfin.example'), findsOneWidget);
    expect(find.textContaining('Keychain'), findsNothing);
    await tap(tester, 'Test it');
    expect(find.textContaining('It works, and has 4 episodes'), findsOneWidget);

    library.token = 'another';
    await tap(tester, 'Test it');
    expect(find.textContaining('doesn\'t accept the sign-in any more'),
        findsOneWidget);
    expect(find.text('Test it'), findsNothing);
    // The Keychain may refuse to save it, which doesn't keep it from working.
    credentials.isBroken = true;
    await tap(tester, 'Sign in again');
    // All but the key is still there.
    await tester.enterText(find.byType(TextField).at(1), 'another');
    await tester.pumpAndSettle();
    await tap(tester, 'Sign in');
    await tap(tester, 'Test it');
    expect(find.textContaining('It works'), findsOneWidget);
    expect(find.textContaining('Keychain'), findsOneWidget);

    await tap(tester, 'Delete module');
    await tap(tester, 'Cancel');
    expect(modules.modules, hasLength(1));
    await tap(tester, 'Delete module');
    await tap(tester, 'Delete');
    expect(modules.modules, isEmpty);
    expect(credentials.secrets, isEmpty);
    expect(find.text('No modules yet'), findsOneWidget);
  });

  testWidgets('a list of modules leads to each of them', (tester) async {
    await open(tester);
    await openLink(tester, 'https://example.com/repository.json');
    expect(find.text('Kept by Starumi.'), findsOneWidget);
    expect(find.text('Version 1.0 by Starumi'), findsNWidgets(2));
    await tap(tester, 'Jellyfin');
    expect(find.text('Your own server'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Close').last);
    await tester.pumpAndSettle();

    expect(find.text('Lists of modules'), findsOneWidget);
    await tap(tester, 'Starumi examples');
    // One of the files has gone.
    await tap(tester, 'Emby');
    expect(find.text('There is nothing at this address.'), findsOneWidget);
    await tap(tester, 'Remove this list');
    expect(modules.repositories, isEmpty);
    expect(find.text('No modules yet'), findsOneWidget);
  });

  testWidgets('all of a list can be added at once', (tester) async {
    await open(tester);
    await openLink(tester, 'https://example.com/repository.json');
    await tap(tester, 'Add all');
    // One of the files has gone, which leaves nothing for the button to do.
    expect(find.text('Couldn\'t add Emby. There is nothing at this address.'),
        findsOneWidget);
    expect(find.text('Added'), findsOneWidget);
    expect(find.text('Add all'), findsNothing);
    expect(modules.modules.map((module) => module.name), ['Jellyfin']);
    expect(credentials.secrets, isEmpty);

    // It asks to sign in on its own page.
    await tester.tap(find.bySemanticsLabel('Close').last);
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('a module can want to know no more than the address',
      (tester) async {
    final open_ = exampleFile('jellyfin');
    server.files['https://example.com/open.json'] = {
      ...open_,
      'name': 'Open',
      'auth': {'type': 'none'},
      // The library only answers to those who have the key.
      'requests': {
        for (final MapEntry(:key, :value) in (open_['requests'] as Map).entries)
          key: {
            ...value as Map,
            'headers': {'Authorization': 'MediaBrowser Token=secret-token'},
          },
      },
    };
    await open(tester);
    await openLink(tester, 'https://example.com/open.json');
    expect(find.text('Server address'), findsOneWidget);
    await tap(tester, 'Continue');
    expect(find.text('Sign in'), findsNothing);
    await tester.enterText(find.byType(TextField), 'jellyfin.example');
    await tester.pumpAndSettle();
    await tap(tester, 'Connect');
    expect(modules.modules.single.isReady, isTrue);
    await tester.pumpAndSettle(const Duration(seconds: 5));
    await tap(tester, 'Open');
    expect(find.text('jellyfin.example'), findsOneWidget);
    expect(find.text('Change the address'), findsOneWidget);
    expect(find.text('Sign out'), findsNothing);
    await tap(tester, 'Test it');
    expect(find.textContaining('It works, and has'), findsOneWidget);
  });

  testWidgets('something else isn\'t taken for a module', (tester) async {
    server.files.addAll({
      'https://example.com/other.json': {'type': 'something'},
      'https://example.com/old.json': {'format': 'starumi.module'},
      'https://example.com/half.json': {
        'formatVersion': 2,
        'id': 'half',
        'name': 'Half',
      },
    });
    await open(tester);
    await openLink(tester, 'https://example.com/other.json');
    expect(find.textContaining('Modules for other apps don\'t work here'),
        findsOneWidget);
    for (final (typed, answer) in [
      ('example.com/old.json', 'format of Starumi 0.8.3'),
      ('example.com/half.json', 'The module is missing “requests”.'),
      ('what is this', 'Enter a valid web address.'),
      ('http://example.com/jellyfin.json', 'Use https://'),
    ]) {
      await tester.enterText(find.byType(TextField), typed);
      await tester.pumpAndSettle();
      await tap(tester, 'Continue');
      expect(find.textContaining(answer), findsOneWidget);
    }
    expect(modules.modules, isEmpty);
  });
}
