import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/modules/module_client.dart';
import 'package:kazumi/services/modules/module_definition.dart';
import 'package:kazumi/services/modules/module_engine.dart';
import 'package:kazumi/services/modules/module_failure.dart';
import 'package:kazumi/services/modules/module_link.dart';
import 'package:kazumi/services/modules/module_server.dart';
import 'package:kazumi/services/modules/show_matcher.dart';
import 'package:kazumi/services/show_details_service.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/private_text.dart';
import 'package:mobx/mobx.dart';

part 'modules_controller.g.dart';

/// A module that somebody has added to the app.
class AddedModule {
  const AddedModule(
    this.definition,
    this.script, {
    this.isOn = true,
    this.stream = '',
  });

  final ModuleDefinition definition;

  /// The script itself, so that the module works when its file has moved.
  final String script;
  final bool isOn;

  /// The name of the stream that was chosen last, where there were several.
  final String stream;

  String get id => definition.id;
  String get name => definition.name;

  /// Where newer versions are. Null for a module from a file.
  Uri? get link => definition.address;

  AddedModule copyWith({bool? isOn, String? stream}) => AddedModule(
        definition,
        script,
        isOn: isOn ?? this.isOn,
        stream: stream ?? this.stream,
      );
}

/// A list of modules that somebody has added to the app.
class AddedRepository {
  const AddedRepository({
    required this.address,
    required this.name,
    this.author = '',
  });

  final Uri address;
  final String name;
  final String author;
}

/// Where the episodes of a show play from.
class ModuleSource {
  const ModuleSource(this.module, this.listing);

  final AddedModule module;
  final ModuleListing listing;
}

/// The video of an episode.
class ModuleVideo {
  const ModuleVideo(this.module, this.streams, this.stream);

  final AddedModule module;

  /// More than one when a site has several servers, languages or qualities.
  final List<ModuleStream> streams;

  /// The one to play.
  final ModuleStream stream;

  /// What to call one of the [streams].
  String nameOf(ModuleStream stream) => stream.name.isNotEmpty
      ? stream.name
      : 'Stream ${streams.indexOf(stream) + 1}';
}

/// What came of asking the modules for a show.
class ShowSearch {
  const ShowSearch({
    this.source,
    this.hasCandidates = false,
    this.problems = const [],
  });

  /// Null when none of them surely has it.
  final ModuleSource? source;

  /// Whether one of them has something that could be the show, by its name.
  final bool hasCandidates;
  final List<(AddedModule, ModuleFailure)> problems;
}

/// Where the modules are kept, and what they had of the shows that were played.
///
/// Starumi 0.8.3 had modules of another kind, which are in the same place under
/// `state` and `show …`. They stay there for whoever goes back.
class ModuleStore {
  const ModuleStore();

  static const _modules = 'modules';
  static const _found = 'found ';

  String? read() => GStorage.modules.get(_modules);
  Future<void> write(String modules) =>
      GStorage.modules.put(_modules, modules);

  String? readScript(String id) => GStorage.modules.get('script $id');
  Future<void> writeScript(String id, String? text) => _put('script $id', text);

  String? readShow(int showId) => GStorage.modules.get('$_found$showId');
  Future<void> writeShow(int showId, String? text) =>
      _put('$_found$showId', text);

  /// The ids of all of them.
  List<int> get shows => [
        for (final key in GStorage.modules.keys)
          if ('$key'.startsWith(_found))
            ?int.tryParse('$key'.substring(_found.length)),
      ];

  static Future<void> _put(String key, String? text) => text == null
      ? GStorage.modules.delete(key)
      : GStorage.modules.put(key, text);
}

class ModulesController = _ModulesController with _$ModulesController;

/// The modules people have added, and what they find for a show.
abstract class _ModulesController with Store {
  _ModulesController({
    ModuleStore store = const ModuleStore(),
    ModuleServer server = const ModuleServer(),
    StartScript startScript = ScriptEngine.start,
    Duration rest = const Duration(minutes: 3),
    Future<List<EpisodeInfo>> Function(int showId, {int? total}) detailsOf =
        ShowDetailsService.episodes,
  })  : _store = store,
        _server = server,
        _startScript = startScript,
        _rest = rest,
        _detailsOf = detailsOf;

  final ModuleStore _store;
  final ModuleServer _server;
  final StartScript _startScript;

  /// How long a script stays ready after it was asked.
  final Duration _rest;
  final Future<List<EpisodeInfo>> Function(int showId, {int? total})
      _detailsOf;

  /// In the order in which they are asked.
  final modules = ObservableList<AddedModule>();
  final repositories = ObservableList<AddedRepository>();

  /// Where the shows play from that were looked for since the app started.
  final sources = ObservableMap<int, ModuleSource>();

  /// Newer versions, by the module.
  final updates = ObservableMap<String, FoundModule>();

  /// The same from the last time they were played, for a show that nobody has
  /// looked for yet. Null when there is nothing.
  final _remembered = <int, ({String module, ModuleListing listing})?>{};

  /// What people have chosen for a show, by its id. Null for one that none of
  /// the modules has.
  final _choices = <int, ({String module, ModuleShow show, int? season})?>{};

  final _searches = <int, ({DateTime at, Future<ShowSearch> result})>{};
  static const _searchLasts = Duration(minutes: 10);

  /// The scripts that are ready, by the module.
  final _running = <String, _Running>{};

  DateTime? _lookedForUpdates;

  /// Whether there is any point in asking.
  bool get canPlay => modules.any((module) => module.isOn);

  @action
  Future<void> init() async {
    final text = _store.read();
    if (text == null) return;
    final Map state;
    try {
      state = jsonDecode(text) as Map;
    } catch (e) {
      KazumiLogger().e('ModulesController: failed to read the modules',
          error: e);
      return;
    }
    List<Map> all(String key) =>
        (state[key] as List? ?? const []).whereType<Map>().toList();
    final read = <AddedModule>[];
    for (final json in all('modules')) {
      try {
        final definition = ModuleDefinition.read(json['file'],
            address: Uri.tryParse('${json['link'] ?? ''}')?.orNull,
            hasScript: true);
        final script = _store.readScript(definition.id);
        if (script == null) continue;
        read.add(AddedModule(
          definition,
          script,
          isOn: json['on'] != false,
          stream: '${json['stream'] ?? ''}',
        ));
      } on ModuleFormatException catch (e) {
        KazumiLogger().w('ModulesController: left out a module', error: e);
      }
    }
    runInAction(() {
      modules
        ..clear()
        ..addAll(read);
      repositories
        ..clear()
        ..addAll([
          for (final json in all('repositories'))
            if (Uri.tryParse('${json['link'] ?? ''}')?.orNull
                case final address?)
              AddedRepository(
                address: address,
                name: '${json['name'] ?? address.host}',
                author: '${json['author'] ?? ''}',
              ),
        ]);
      for (final json in all('choices')) {
        final (id, module, show) = (
          json['id'],
          json['module'],
          ModuleShow.fromJson(json['show']),
        );
        if (id is! int) continue;
        if (module == null) _choices[id] = null;
        if (module is! String || show == null) continue;
        _choices[id] = (
          module: module,
          show: show,
          season: json['season'] is int ? json['season'] as int : null,
        );
      }
    });
  }

  Future<void> _save() => _store.write(jsonEncode({
        'modules': [
          for (final module in modules)
            {
              'file': module.definition.json,
              'link': ?module.link?.toString(),
              if (!module.isOn) 'on': false,
              if (module.stream.isNotEmpty) 'stream': module.stream,
            },
        ],
        'repositories': [
          for (final repository in repositories)
            {
              'link': '${repository.address}',
              'name': repository.name,
              'author': repository.author,
            },
        ],
        'choices': [
          for (final MapEntry(:key, :value) in _choices.entries)
            {
              'id': key,
              'module': ?value?.module,
              'show': ?value?.show.toJson(),
              'season': ?value?.season,
            },
        ],
      }));

  AddedModule? moduleWith(String id) =>
      modules.where((module) => module.id == id).firstOrNull;

  /// Whatever was found may be different after a change of the modules.
  @action
  Future<void> _change(void Function() change) {
    change();
    _searches.clear();
    sources.clear();
    return _save();
  }

  /// Reads what is at [address]. With [isGuess] nobody has said whether it
  /// starts with http:// or https://. The script of a module is tried out, so
  /// that one that can't work is noticed before it is added.
  Future<FoundFile> open(Uri address, {bool isGuess = false}) async {
    if (isGuess && !await _server.addresses.isAtHome(address.host)) {
      address = address.replace(scheme: 'https');
    }
    final found = await ModuleLink(_server).open(address);
    if (found is FoundModule) await _tryOut(found);
    return found;
  }

  /// The same for [files], by their names.
  Future<FoundModule> read(Map<String, List<int>> files) async {
    final found = await ModuleLink(_server).read(files);
    await _tryOut(found);
    return found;
  }

  Future<void> _tryOut(FoundModule found) async =>
      (await _start(found.module, found.script)).close();

  /// Adds what [found] describes. It takes the place of the same module when
  /// that is already there.
  Future<void> add(FoundModule found) async {
    final module = AddedModule(found.module, found.script);
    await _store.writeScript(module.id, found.script);
    _stop(module.id);
    await _change(() {
      final index = modules.indexWhere((other) => other.id == module.id);
      index < 0 ? modules.add(module) : modules[index] = module;
      updates.remove(module.id);
    });
  }

  /// Adds what [list] has and the app doesn't, and returns why that didn't work
  /// for some.
  Future<Map<RepositoryEntry, ModuleFailure>> addAll(
      ModuleRepository list) async {
    final wanted = [
      for (final entry in list.modules)
        if (moduleWith(entry.id) == null) entry,
    ];
    final found = <RepositoryEntry, FoundModule>{};
    final problems = <RepositoryEntry, ModuleFailure>{};
    // A few at a time, since a list can be long.
    for (final some in wanted.slices(4)) {
      await Future.wait(some.map((entry) async {
        try {
          final module = found[entry] = await openEntry(entry);
          await _store.writeScript(module.module.id, module.script);
        } on ModuleFailure catch (failure) {
          problems[entry] = failure;
        }
      }));
    }
    await _change(() {
      // In the order of the list, whichever came first.
      for (final entry in wanted) {
        final module = found[entry];
        if (module == null || moduleWith(entry.id) != null) continue;
        modules.add(AddedModule(module.module, module.script));
      }
    });
    return problems;
  }

  /// Reads the module that a list leads to.
  Future<FoundModule> openEntry(RepositoryEntry entry) async {
    final found = await open(entry.address);
    if (found is! FoundModule) {
      throw const ModuleFailure('This is another list, and not a module');
    }
    return found;
  }

  /// Takes the newer version of [module].
  Future<void> update(AddedModule module) async {
    final found = updates[module.id];
    if (found == null) return;
    await _store.writeScript(module.id, found.script);
    _stop(module.id);
    await _change(() {
      final index = modules.indexWhere((other) => other.id == module.id);
      if (index >= 0) {
        modules[index] = AddedModule(found.module, found.script,
            isOn: module.isOn, stream: module.stream);
      }
      updates.remove(module.id);
    });
  }

  Future<void> remove(AddedModule module) async {
    _stop(module.id);
    await _change(() {
      modules.removeWhere((other) => other.id == module.id);
      updates.remove(module.id);
      _choices.removeWhere((_, choice) => choice?.module == module.id);
    });
    await _store.writeScript(module.id, null);
    for (final show in _store.shows) {
      if (_recall(show)?.module == module.id) await _forget(show);
    }
  }

  Future<void> setOn(AddedModule module, bool isOn) {
    if (!isOn) _stop(module.id);
    return _change(() => _replace(module.copyWith(isOn: isOn)));
  }

  /// Puts the module at [from] where the one at [to] is.
  Future<void> move(int from, int to) =>
      _change(() => modules.insert(to, modules.removeAt(from)));

  @action
  void _replace(AddedModule module) {
    final index = modules.indexWhere((other) => other.id == module.id);
    if (index >= 0) modules[index] = module;
  }

  /// Hands the script of [module] to [ask], and starts it if need be.
  Future<T> _asking<T>(AddedModule module,
      Future<T> Function(ModuleClient client) ask) async {
    var running = _running[module.id];
    // One that has come to an end by itself is started again.
    if (running == null || running.client?.isRunning == false) {
      running?.client?.close();
      running = _running[module.id] =
          _Running(_start(module.definition, module.script));
    }
    running
      ..users += 1
      ..rest?.cancel();
    try {
      final client = running.client ??= await running.starting;
      return await ask(client);
    } finally {
      running.users--;
      if (running.client == null) {
        // It couldn't be started.
        if (_running[module.id] == running) _running.remove(module.id);
      } else if (running.users == 0) {
        final idle = running;
        void end() {
          if (_running[module.id] == idle) _stop(module.id);
        }

        _rest == Duration.zero ? end() : idle.rest = Timer(_rest, end);
      }
    }
  }

  Future<ModuleClient> _start(ModuleDefinition module, String script) async {
    final site = await _server.siteOf(module);
    ModuleClient? client;
    try {
      final engine =
          await _startScript(script, ask: site.ask, name: module.name);
      client = ModuleClient(module, engine, site)..check();
      return client;
    } catch (_) {
      client == null ? site.close() : client.close();
      rethrow;
    }
  }

  void _stop(String id) {
    final running = _running.remove(id);
    if (running == null) return;
    running.rest?.cancel();
    unawaited(running.starting.then((client) => client.close(),
        onError: (_) {}));
  }

  /// What to look for in a test. Most sites have one of them, and the last one
  /// is in the names of many shows.
  static const _wellKnown = ['One Piece', 'Naruto', 'Frieren', 'a'];

  static const _howFar = [
    'It finds no shows',
    'It finds shows, but no episodes',
    'It finds episodes, but no video',
  ];

  /// Goes the whole way to a video and says what came of it.
  Future<String> test(AddedModule module) => _asking(module, (client) async {
        var step = 0;
        ModuleFailure? failure;
        void reach(int next) {
          if (next <= step) return;
          step = next;
          // Some scripts only fail when a site doesn't have a show.
          failure = null;
        }

        for (final title in _wellKnown) {
          try {
            for (final show in (await client.find(title)).take(3)) {
              reach(1);
              final episodes = await client.episodesOf(show);
              if (episodes.isEmpty) continue;
              reach(2);
              // The first in the list may be a special that is only announced.
              final episode = episodes.firstWhere(
                  (episode) => episode.number == 1,
                  orElse: () => episodes.first);
              final streams = await client.streamsOf(episode);
              await client.look(_best(streams, module.stream));
              return episodes.length == 1
                  ? 'It works, and has “${show.title}”'
                  : 'It works, and has ${episodes.length} episodes of '
                      '“${show.title}”';
            }
          } on ModuleFailure catch (e) {
            // The first one says the most. A script that had to be stopped only
            // says that it has stopped from then on.
            failure ??= e;
          }
        }
        throw ModuleFailure([_howFar[step], ?failure?.message].join('. '));
      }).timeout(
        const Duration(seconds: 90),
        onTimeout: () => throw const ModuleFailure('It takes too long to '
            'answer'),
      );

  /// Looks for newer versions, at most once an hour.
  Future<void> lookForUpdates() async {
    final now = DateTime.now();
    if (_lookedForUpdates case final last?
        when now.difference(last) < const Duration(hours: 1)) {
      return;
    }
    _lookedForUpdates = now;
    await Future.wait([
      for (final module in modules.toList())
        if (module.link case final link?) _lookForUpdate(module, link),
    ]);
  }

  Future<void> _lookForUpdate(AddedModule module, Uri link) async {
    try {
      final found = await ModuleLink(_server).openIf(
          link,
          (now) =>
              isNewerVersion(now.version, module.definition.version));
      if (found is! FoundModule) return;
      await _tryOut(found);
      runInAction(() => updates[module.id] = found);
    } on ModuleFailure {
      // There is always another time.
    }
  }

  Future<void> addRepository(ModuleRepository repository) => _change(() {
        repositories
          ..removeWhere((other) => other.address == repository.address)
          ..add(AddedRepository(
            address: repository.address,
            name: repository.name,
            author: repository.author,
          ));
      });

  Future<void> removeRepository(AddedRepository repository) => _change(() =>
      repositories.removeWhere((other) => other.address == repository.address));

  /// Asks the modules for [show]. What they said is good for ten minutes.
  Future<ShowSearch> search(BangumiItem show) {
    final last = _searches[show.id];
    if (last != null && DateTime.now().difference(last.at) < _searchLasts) {
      return last.result;
    }
    final result = _search(show);
    final search = (at: DateTime.now(), result: result);
    _searches[show.id] = search;
    unawaited(result.then((found) {
      // Something changed in the meantime.
      if (_searches[show.id] != search) return;
      // A site that didn't answer may do so the next time.
      if (found.problems.isNotEmpty) _searches.remove(show.id);
      runInAction(() {
        if (found.source case final source?) {
          sources[show.id] = source;
          return;
        }
        sources.remove(show.id);
        // Everybody was asked, and nobody has it any more.
        if (found.problems.isEmpty) unawaited(_forget(show.id));
      });
    }));
    return result;
  }

  /// Leaves out the modules [without] which it has to go.
  Future<ShowSearch> _search(BangumiItem show,
      {Set<String> without = const {}}) async {
    final asked = [
      for (final module in modules)
        if (module.isOn && !without.contains(module.id)) module,
    ];
    if (asked.isEmpty || isNowhere(show.id)) return const ShowSearch();
    final wanted = WantedShow(show, episodes: await _knownOf(show));
    if (await _chosen(show.id, asked, wanted) case final source?) {
      return ShowSearch(source: source);
    }
    final answers = await _askInOrder(asked, wanted);
    final problems = <(AddedModule, ModuleFailure)>[];
    var hasCandidates = false;
    for (final (i, module) in asked.indexed) {
      final answer = answers[i];
      if (answer?.failure case final failure?) problems.add((module, failure));
      if (answer?.listing case final listing?) {
        return ShowSearch(
            source: ModuleSource(module, listing), problems: problems);
      }
      hasCandidates |= answer?.hasCandidates ?? false;
    }
    return ShowSearch(hasCandidates: hasCandidates, problems: problems);
  }

  static const _patienceForOthers = Duration(seconds: 4);

  /// Asks until it is known which of [asked] is the first to have the show, and
  /// only a few at a time, so that a long list doesn't set all of its sites
  /// going. Once one has it, those before it get a little more time. Null for
  /// one that nobody waited for.
  Future<List<_Answer?>> _askInOrder(
      List<AddedModule> asked, WantedShow wanted) {
    final answers = List<_Answer?>.filled(asked.length, null);
    final done = Completer<List<_Answer?>>();
    Timer? patience;
    void end() {
      patience?.cancel();
      if (!done.isCompleted) done.complete(List.of(answers));
    }

    var next = 0;
    Future<void> work() async {
      while (next < asked.length && !done.isCompleted) {
        final i = next++;
        answers[i] = await _askFor(asked[i], wanted);
        final first = answers.indexWhere((answer) => answer?.listing != null);
        final before = first < 0 ? answers : answers.take(first);
        if (!before.contains(null)) return end();
        if (first < 0) continue;
        // Those after it don't matter any more.
        patience ??= Timer(_patienceForOthers, end);
        return;
      }
    }

    for (var i = 0; i < 3; i++) {
      unawaited(work());
    }
    return done.future;
  }

  Future<List<EpisodeInfo>> _knownOf(BangumiItem show) =>
      _detailsOf(show.id, total: show.episodeCount)
          .timeout(const Duration(seconds: 5), onTimeout: () => const [])
          .catchError((_) => const <EpisodeInfo>[]);

  /// Null when nothing was chosen or it isn't there any more.
  Future<ModuleSource?> _chosen(
      int showId, List<AddedModule> asked, WantedShow wanted) async {
    final choice = _choices[showId];
    if (choice == null) return null;
    final module =
        asked.where((module) => module.id == choice.module).firstOrNull;
    if (module == null) return null;
    try {
      final episodes = await _asking(
          module, (client) => client.episodesOf(choice.show));
      final listing = wanted.listing(choice.show, episodes,
          isChosen: true, season: choice.season);
      return listing.episodes.isEmpty ? null : ModuleSource(module, listing);
    } catch (e) {
      // It is looked for like any other, which also says what is wrong.
      return null;
    }
  }

  Future<_Answer> _askFor(AddedModule module, WantedShow wanted) async {
    final found = <String, ModuleShow>{};
    ModuleListing? listing;
    ModuleFailure? missed;
    final failures = <ModuleFailure>[];
    try {
      await _asking(module, (client) async {
        for (final title in wanted.searches) {
          // Some scripts fail when a site has nothing by a name. Twice in a row
          // it is the site itself.
          if (failures.length > 1) return;
          try {
            final fresh = [
              for (final show in await client.find(title))
                if (!found.containsKey(show.id)) show,
            ];
            for (final show in fresh) {
              found[show.id] = show;
            }
            for (final show in (await _ranked(client, fresh, wanted)).take(3)) {
              if (wanted.fitOf(show) == Fit.other) break;
              final List<ModuleEpisode> episodes;
              try {
                episodes = await client.episodesOf(show);
              } on ModuleFailure catch (failure) {
                // It could have been the one.
                missed ??= failure;
                failures.add(failure);
                continue;
              }
              final tried = wanted.listing(show, episodes);
              if (tried.isSure) {
                listing = tried;
                return;
              }
            }
          } on ModuleFailure catch (failure) {
            failures.add(failure);
          }
        }
      }).timeout(const Duration(seconds: 40),
          onTimeout: () => throw const ModuleFailure('It takes too long to '
              'answer. Try again'));
    } on ModuleFailure catch (failure) {
      failures.add(failure);
    } catch (e, stackTrace) {
      // One module that misbehaves must not stop the others.
      KazumiLogger().e('ModulesController: ${module.name} failed',
          error: withoutAddresses('$e'), stackTrace: stackTrace);
      failures.add(const ModuleFailure('The module doesn\'t work'));
    }
    return (
      listing: listing,
      hasCandidates:
          found.values.any((show) => wanted.fitOf(show) != Fit.other),
      failure: listing != null
          ? null
          : missed ?? (found.isEmpty ? failures.firstOrNull : null),
    );
  }

  /// The likeliest first, and otherwise in the order of the site. Two of the
  /// same name, such as a series and its remake, are told apart by the year,
  /// for which the module has to be asked.
  static Future<List<ModuleShow>> _ranked(ModuleClient client,
      List<ModuleShow> shows, WantedShow wanted) async {
    var ranked = List.of(shows);
    void sort() => mergeSort(ranked,
        compare: (a, b) => wanted.rankOf(a).compareTo(wanted.rankOf(b)));
    sort();
    if (wanted.year == null || ranked.isEmpty) return ranked;
    final best = wanted.rankOf(ranked.first);
    final alike = ranked
        .takeWhile((show) =>
            wanted.fitOf(show) == Fit.same && wanted.rankOf(show) == best)
        .take(4)
        .toList();
    if (alike.length < 2) return ranked;
    final years = await Future.wait([
      for (final show in alike)
        show.year != null
            ? Future.value(show.year)
            : client.yearOf(show).catchError((_) => null),
    ]);
    ranked = [
      for (final (i, show) in alike.indexed) show.from(years[i]),
      ...ranked.skip(alike.length),
    ];
    sort();
    return ranked;
  }

  /// What could be [show] in a module, the best first. With a [title] somebody
  /// has typed it goes by that.
  Future<List<ModuleShow>> candidates(AddedModule module, BangumiItem show,
          {String? title}) =>
      _asking(module, (client) async {
        final wanted = WantedShow(show);
        final found = <String, ModuleShow>{};
        ModuleFailure? failure;
        for (final name in title == null ? wanted.searches : [title]) {
          try {
            for (final show in await client.find(name)) {
              found.putIfAbsent(show.id, () => show);
            }
          } on ModuleFailure catch (e) {
            // See [_askFor].
            if (failure != null) break;
            failure = e;
          }
        }
        if (found.isEmpty && failure != null) throw failure;
        final shows = found.values.toList();
        return title == null ? _ranked(client, shows, wanted) : shows;
      });

  /// The seasons of [found] with the number of their episodes. Empty when it is
  /// clear which of them is [show].
  Future<Map<int?, int>> seasonsToChoose(
          BangumiItem show, AddedModule module, ModuleShow found) =>
      _asking(module, (client) async {
        final episodes = await client.episodesOf(found);
        if (episodes.isEmpty) {
          throw ModuleFailure('“${found.title}” has no episodes');
        }
        final wanted = WantedShow(show, episodes: await _knownOf(show));
        final listing = wanted.listing(found, episodes, isChosen: true);
        if (listing.isClear && listing.episodes.isNotEmpty) return const {};
        final counts = <int?, int>{};
        for (final episode in episodes) {
          counts[episode.season] = (counts[episode.season] ?? 0) + 1;
        }
        return counts;
      });

  /// Remembers where [show] plays from.
  Future<ShowSearch> choose(
    BangumiItem show,
    AddedModule module,
    ModuleShow found, {
    int? season,
  }) =>
      _choose(show, (module: module.id, show: found, season: season));

  /// Whether somebody has said that none of the modules has a show.
  bool isNowhere(int showId) =>
      _choices.containsKey(showId) && _choices[showId] == null;

  /// Remembers that none of the modules has [show].
  Future<ShowSearch> chooseNone(BangumiItem show) => _choose(show, null);

  Future<ShowSearch> _choose(BangumiItem show,
      ({String module, ModuleShow show, int? season})? choice) async {
    _choices[show.id] = choice;
    _searches.remove(show.id);
    await _save();
    return search(show);
  }

  /// Where a show plays from, as far as that is known without asking.
  ModuleSource? sourceOf(int showId) {
    final source = sources[showId];
    if (source != null) return source;
    final last = _remembered.putIfAbsent(showId, () => _recall(showId));
    if (last == null) return null;
    final module = moduleWith(last.module);
    return module == null || !module.isOn
        ? null
        : ModuleSource(module, last.listing);
  }

  ({String module, ModuleListing listing})? _recall(int showId) {
    final text = _store.readShow(showId);
    if (text == null) return null;
    try {
      final json = jsonDecode(text) as Map;
      final listing = ModuleListing.fromJson(json['listing']);
      return listing == null
          ? null
          : (module: '${json['module']}', listing: listing);
    } catch (e) {
      KazumiLogger().w('ModulesController: failed to read a show', error: e);
      return null;
    }
  }

  Future<void> _remember(int showId, ModuleSource source) async {
    final text = jsonEncode({
      'module': source.module.id,
      'listing': source.listing.toJson(),
    });
    if (_store.readShow(showId) == text) return;
    _remembered[showId] = (module: source.module.id, listing: source.listing);
    await _store.writeShow(showId, text);
  }

  Future<void> _forget(int showId) async {
    _remembered[showId] = null;
    if (_store.readShow(showId) != null) await _store.writeShow(showId, null);
  }

  /// Asks for the video of an episode. Its address is only good for a while, so
  /// it is never kept.
  ///
  /// A site that has the show may still not hand out the video, so the next
  /// module that has it is asked as well.
  Future<ModuleVideo> play(BangumiItem show, int episode) async {
    ModuleFailure? failure;
    final tried = <(String, String)>{};
    Future<ModuleVideo?> from(ModuleSource? source) async {
      final found = source?.listing.episodes[episode];
      if (found == null || !tried.add((source!.module.id, found.id))) {
        return null;
      }
      try {
        return await _play(show.id, source, found);
      } on ModuleFailure catch (e) {
        failure ??= e;
        return null;
      }
    }

    if (await from(sourceOf(show.id)) case final video?) return video;
    // The site may have changed since somebody looked.
    var search = await this.search(show);
    if (await from(search.source) case final video?) return video;
    final without = <String>{};
    while (search.source != null && _choices[show.id] == null) {
      without.add(search.source!.module.id);
      search = await _search(show, without: without);
      if (await from(search.source) case final video?) {
        final found = search;
        _searches[show.id] = (at: DateTime.now(), result: Future.value(found));
        runInAction(() => sources[show.id] = found.source!);
        return video;
      }
    }
    throw failure ??
        search.problems.firstOrNull?.$2 ??
        ModuleFailure('Episode $episode has no video yet');
  }

  Future<ModuleVideo> _play(
      int showId, ModuleSource source, ModuleEpisode episode) async {
    final module = moduleWith(source.module.id) ?? source.module;
    final streams =
        await _asking(module, (client) => client.streamsOf(episode));
    unawaited(_remember(showId, source));
    return ModuleVideo(module, streams, _best(streams, module.stream));
  }

  static final _resolution = RegExp(r'\b(\d{3,4})\s*p\b', caseSensitive: false);

  /// The one called [wanted], which was chosen the last time. Otherwise it is
  /// the first, in the best quality that there is of it.
  static ModuleStream _best(List<ModuleStream> streams, String wanted) {
    if (wanted.isNotEmpty) {
      for (final stream in streams) {
        if (stream.name == wanted) return stream;
      }
    }
    String kind(ModuleStream stream) =>
        stream.name.replaceAll(_resolution, '').trim();
    int height(ModuleStream stream) =>
        int.parse(_resolution.firstMatch(stream.name)?.group(1) ?? '0');
    return streams
        .where((stream) => kind(stream) == kind(streams.first))
        .reduce((best, other) => height(other) > height(best) ? other : best);
  }

  /// Plays the streams called like [stream] from now on, for all episodes of
  /// [module].
  Future<void> prefer(AddedModule module, ModuleStream stream) {
    _replace((moduleWith(module.id) ?? module).copyWith(stream: stream.name));
    return _save();
  }
}

/// What came of asking one module.
typedef _Answer = ({
  ModuleListing? listing,
  bool hasCandidates,
  ModuleFailure? failure,
});

/// A script that is ready, or about to be.
class _Running {
  _Running(this.starting);

  final Future<ModuleClient> starting;

  /// Null until it has started.
  ModuleClient? client;

  /// How many are waiting for it.
  int users = 0;

  /// Ends it when nobody has asked for a while.
  Timer? rest;
}

extension on Uri {
  /// An empty text is a valid address, but not one of anything.
  Uri? get orNull => host.isEmpty ? null : this;
}
