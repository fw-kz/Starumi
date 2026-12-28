import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/services/modules/module_definition.dart';
import 'package:kazumi/services/modules/module_engine.dart';
import 'package:kazumi/services/modules/module_failure.dart';
import 'package:kazumi/services/modules/module_link.dart';
import 'package:kazumi/services/modules/module_server.dart';
import 'package:kazumi/services/modules/module_web.dart';

/// The file of a module.
Map<String, dynamic> moduleFile(
  String name, {
  String version = '1.0',
  Map<String, Object?> more = const {},
}) =>
    {
      'sourceName': name,
      'author': {'name': 'Somebody'},
      'version': version,
      'language': 'English (SUB)',
      'quality': '1080p',
      'baseUrl': 'https://site.example/',
      'searchBaseUrl': 'https://site.example/search?q=%s',
      'scriptUrl': '$name.js',
      'asyncJS': true,
      ...more,
    };

/// A module as it was found behind a link. Its script is its name, which is how
/// [FakeSites] knows whose it is.
FoundModule foundModule(String name, {String version = '1.0'}) => FoundModule(
      ModuleDefinition.read(moduleFile(name, version: version),
          address: Uri.parse('https://example.com/$name.json')),
      name,
    );

/// A site with shows, and what the script of a module says about it. There is
/// neither a network nor JavaScript in it.
class FakeSite {
  /// What it finds by a part of the title.
  List<Map<String, Object?>> shows = [
    {'title': 'Frieren: Beyond Journey\'s End', 'href': 's1'},
    {'title': 'Your Name.', 'href': 'f1'},
  ];

  /// By the show.
  Map<String, List<Map<String, Object?>>> episodes = {
    's1': [
      for (var number = 1; number <= 3; number++)
        {'number': number, 'href': 'e$number'},
    ],
    'f1': [
      {'number': 1, 'href': 'f1'},
    ],
  };

  /// By the show.
  Map<String, String> years = {};

  /// By the episode. The others have one of their own name.
  Map<String, Object?> streams = {};

  /// The episodes whose video has gone.
  Set<String> missing = {};

  /// What the script was called for, such as "extractEpisodes s1".
  final asked = <String>[];
  bool isOff = false;

  /// What it says instead of an answer, once each.
  final mistakes = <String>[];

  /// Holds the answers back for as long as it isn't complete.
  Completer<void>? holds;

  /// How often the script was started, and how many of them are going.
  int started = 0;
  int running = 0;

  Future<Object?> answer(String function, String word) async {
    asked.add('$function $word');
    await holds?.future;
    if (isOff) throw const ModuleFailure('The site is off');
    if (mistakes.isNotEmpty) throw ModuleFailure(mistakes.removeAt(0));
    return switch (function) {
      'searchResults' => [
          for (final show in shows)
            if ('${show['title']}'.toLowerCase().contains(word.toLowerCase()))
              show,
        ],
      'extractDetails' => [
          {'airdate': years[word]},
        ],
      'extractEpisodes' => episodes[word] ?? const [],
      _ => missing.contains(word)
          ? {'streams': const []}
          : streams[word] ?? {'stream': 'https://media.example/$word.m3u8'},
    };
  }
}

/// The scripts of some sites, each by its text.
class FakeSites {
  FakeSites(this.sites);

  final Map<String, FakeSite> sites;

  Future<ModuleEngine> start(String script,
      {required AskSite ask, required String name}) async {
    final site = sites[script];
    if (site == null) {
      throw const ModuleFailure('The script of the module can\'t be run');
    }
    return FakeEngine(site);
  }
}

class FakeEngine implements ModuleEngine {
  FakeEngine(this._site) {
    _site
      ..started += 1
      ..running += 1;
  }

  final FakeSite _site;

  @override
  Map<String, bool> get functions => const {
        'searchResults': true,
        'extractDetails': true,
        'extractEpisodes': true,
        'extractStreamUrl': true,
      };

  @override
  final lacks = <String>{};

  @override
  String? complaint;

  @override
  bool isRunning = true;

  @override
  Future<String> call(String function, List<Object?> words) async =>
      jsonEncode(await _site.answer(function, '${words.single}'));

  @override
  void close() {
    if (isRunning) _site.running--;
    isRunning = false;
  }
}

/// Hands out files without a network, and has every video.
class FakeServer extends ModuleServer {
  FakeServer()
      : super(
          addresses: ModuleAddresses(
              lookUp: (_) async => [InternetAddress('203.0.113.1')]),
        );

  /// By their addresses: the text of a script, or what is written as JSON.
  final files = <String, Object>{};

  /// Puts a module there with its script, as [foundModule] describes it.
  void add(Map<String, dynamic> file) {
    final name = file['sourceName'];
    files['https://example.com/$name.json'] = file;
    files['https://example.com/$name.js'] = '$name';
  }

  @override
  Future<Uint8List> fetch(Uri address) async => switch (files['$address']) {
        null => throw const ModuleFailure('There is nothing at this address',
            isMissing: true),
        final String text => utf8.encode(text),
        final json => utf8.encode(jsonEncode(json)),
      };

  @override
  Future<ModuleSite> siteOf(ModuleDefinition module) async => _Videos(this);
}

class _Videos extends ModuleSite {
  _Videos(super.server) : super(isAtHome: false);

  @override
  Future<ModuleAnswer> ask(ModuleRequest request, {bool reads = true}) async =>
      ModuleAnswer(
        status: 206,
        address: request.address,
        headers: const {},
        bytes: Uint8List(1),
      );
}

/// Keeps the list of modules for as long as a test runs.
class FakeStore implements ModuleStore {
  String? text;
  final scripts = <String, String>{};
  final _shows = <int, String>{};

  @override
  String? read() => text;

  @override
  Future<void> write(String modules) async => text = modules;

  @override
  String? readScript(String id) => scripts[id];

  @override
  Future<void> writeScript(String id, String? text) async =>
      text == null ? scripts.remove(id) : scripts[id] = text;

  @override
  List<int> get shows => _shows.keys.toList();

  @override
  String? readShow(int showId) => _shows[showId];

  @override
  Future<void> writeShow(int showId, String? text) async =>
      text == null ? _shows.remove(showId) : _shows[showId] = text;
}
