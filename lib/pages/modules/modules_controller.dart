import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/history/history_sync.dart'
    show HistorySyncDevice;
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/modules/module_accounts.dart';
import 'package:kazumi/services/modules/module_client.dart';
import 'package:kazumi/services/modules/module_definition.dart';
import 'package:kazumi/services/modules/module_link.dart';
import 'package:kazumi/services/modules/module_server.dart';
import 'package:kazumi/services/modules/show_matcher.dart';
import 'package:kazumi/services/show_details_service.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:mobx/mobx.dart';

part 'modules_controller.g.dart';

/// A module that somebody has added to the app.
class AddedModule {
  const AddedModule(
    this.definition, {
    this.link,
    this.isOn = true,
    this.account,
    this.isExpired = false,
    this.isKept = true,
  });

  final ModuleDefinition definition;

  /// Where newer versions are. Null for a module from a file.
  final Uri? link;
  final bool isOn;

  /// What came of signing in. Null when nobody is signed in.
  final Map<String, String>? account;

  /// Whether the server doesn't accept [account] any more.
  final bool isExpired;

  /// Whether [account] is still there the next time the app opens.
  final bool isKept;

  String get id => definition.id;
  String get name => definition.name;

  bool get needsSignIn =>
      definition.needsSignIn && (account == null || isExpired);
  bool get isReady => isOn && !needsSignIn;

  AddedModule copyWith({
    ModuleDefinition? definition,
    Uri? link,
    bool? isOn,
    Map<String, String>? Function()? account,
    bool? isExpired,
    bool? isKept,
  }) =>
      AddedModule(
        definition ?? this.definition,
        link: link ?? this.link,
        isOn: isOn ?? this.isOn,
        account: account == null ? this.account : account(),
        isExpired: isExpired ?? this.isExpired,
        isKept: isKept ?? this.isKept,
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
class ModuleStore {
  const ModuleStore();

  static const _state = 'state';

  String? read() => GStorage.modules.get(_state);
  Future<void> write(String state) => GStorage.modules.put(_state, state);

  static String _keyOf(int showId) => 'show $showId';

  String? readShow(int showId) => GStorage.modules.get(_keyOf(showId));
  Future<void> writeShow(int showId, String? text) => text == null
      ? GStorage.modules.delete(_keyOf(showId))
      : GStorage.modules.put(_keyOf(showId), text);

  /// The ids of all of them.
  List<int> get shows => [
        for (final key in GStorage.modules.keys)
          if ('$key'.split(' ') case ['show', final id]) int.parse(id),
      ];
}

class ModulesController = _ModulesController with _$ModulesController;

/// The modules people have added, and what they find for a show.
abstract class _ModulesController with Store {
  _ModulesController({
    ModuleStore store = const ModuleStore(),
    ModuleAccounts accounts = const ModuleAccounts(),
    ModuleServer server = const ModuleServer(),
    Future<List<EpisodeInfo>> Function(int showId, {int? total}) detailsOf =
        ShowDetailsService.episodes,
  })  : _store = store,
        _accounts = accounts,
        _server = server,
        _detailsOf = detailsOf;

  final ModuleStore _store;
  final ModuleAccounts _accounts;
  final ModuleServer _server;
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

  String _device = '';
  DateTime? _lookedForUpdates;

  /// Whether there is any point in asking.
  bool get canPlay => modules.any((module) => module.isReady);

  /// A module whose server doesn't accept the sign-in any more.
  AddedModule? get signedOut => modules
      .where((module) => module.isOn && module.isExpired)
      .firstOrNull;

  @action
  Future<void> init() async {
    final text = _store.read();
    if (text == null) {
      await _accounts.deleteAll();
      return;
    }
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
    _device = '${state['device'] ?? ''}';
    final read = <AddedModule>[];
    for (final json in all('modules')) {
      try {
        final definition = ModuleDefinition.read(json['file']);
        read.add(AddedModule(
          definition,
          link: Uri.tryParse('${json['link'] ?? ''}')?.orNull,
          isOn: json['on'] != false,
          account: definition.needsSignIn
              ? await _accounts.read(definition.id)
              : null,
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
        'device': _device,
        'modules': [
          for (final module in modules)
            {
              'file': module.definition.json,
              'link': ?module.link?.toString(),
              if (!module.isOn) 'on': false,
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
    _forgetSearches();
    return _save();
  }

  @action
  void _forgetSearches() {
    _searches.clear();
    sources.clear();
  }

  @action
  void _replace(AddedModule module) {
    final index = modules.indexWhere((other) => other.id == module.id);
    if (index < 0) return;
    modules[index] = module;
    _forgetSearches();
  }

  ModuleClient _clientOf(ModuleDefinition module, Map<String, String>? account,
      {bool isSigningIn = false}) {
    if (_device.isEmpty) _device = HistorySyncDevice.generateDeviceId();
    return ModuleClient(module,
        server: _server,
        device: _device,
        account: account ?? const {},
        isSigningIn: isSigningIn);
  }

  /// Reads what is at [address]. With [isGuess] nobody has said whether it
  /// starts with http:// or https://.
  Future<FoundFile> open(Uri address, {bool isGuess = false}) async {
    final addresses = _server.addresses;
    if (isGuess && !await addresses.isAtHome(address.host)) {
      address = address.replace(scheme: 'https');
    }
    await addresses.check(address);
    return ModuleLink(_server).open(address);
  }

  /// Adds what [found] describes, with the [account] of a sign-in. It takes the
  /// place of the same module when that is already there.
  Future<void> add(FoundModule found, {Map<String, String>? account}) async {
    final definition = found.module;
    final isKept =
        account == null || await _accounts.write(definition.id, account);
    await _change(() {
      final known = moduleWith(definition.id);
      final module = AddedModule(
        definition,
        link: found.address,
        account: account,
        isKept: isKept,
      );
      if (known == null) {
        modules.add(module);
      } else {
        modules[modules.indexOf(known)] = module;
      }
      updates.remove(definition.id);
    });
  }

  /// Adds what [list] has and the app doesn't, and returns why that didn't work
  /// for some. People sign in to them afterwards, on the page of each.
  Future<Map<RepositoryEntry, ModuleFailure>> addAll(
      ModuleRepository list) async {
    final wanted = [
      for (final entry in list.modules)
        if (moduleWith(entry.id) == null) entry,
    ];
    final files = <RepositoryEntry, FoundModule>{};
    final problems = <RepositoryEntry, ModuleFailure>{};
    Future<void> read(RepositoryEntry entry) async {
      try {
        files[entry] = await openEntry(entry);
      } on ModuleFailure catch (failure) {
        problems[entry] = failure;
      }
    }

    // A few at a time, since a list can be long.
    for (final some in wanted.slices(4)) {
      await Future.wait(some.map(read));
    }
    await _change(() {
      // In the order of the list, whichever came first.
      for (final entry in wanted) {
        final file = files[entry];
        if (file == null || moduleWith(entry.id) != null) continue;
        modules.add(AddedModule(file.module, link: file.address));
      }
    });
    return problems;
  }

  /// Reads the file of a module that is in a list.
  Future<FoundModule> openEntry(RepositoryEntry entry) async {
    final found = await open(entry.address);
    if (found is! FoundModule) {
      throw const ModuleFailure('This isn\'t a module for Starumi');
    }
    if (found.module.id != entry.id) {
      throw ModuleFailure('The list calls it “${entry.id}”, but it is '
          '“${found.module.id}”');
    }
    return found;
  }

  /// Takes the newer version of [module]. When it wants to sign in differently
  /// or somewhere else, it doesn't get what was entered for the old one.
  Future<void> update(AddedModule module) async {
    final found = updates[module.id];
    if (found == null) return;
    String accountOf(ModuleDefinition definition) => jsonEncode(
        [definition.json['baseUrl'], definition.json['signIn']]);
    final same =
        accountOf(found.module) == accountOf(module.definition);
    if (!same) await _accounts.delete(module.id);
    await _change(() {
      _replace(module.copyWith(
        definition: found.module,
        link: found.address,
        account: same ? null : () => null,
      ));
      updates.remove(module.id);
    });
  }

  Future<void> remove(AddedModule module) async {
    await _accounts.delete(module.id);
    await _change(() {
      modules.removeWhere((other) => other.id == module.id);
      updates.remove(module.id);
      _choices.removeWhere((_, choice) => choice?.module == module.id);
    });
    for (final show in _store.shows) {
      if (_recall(show)?.module == module.id) await _forget(show);
    }
  }

  Future<void> setOn(AddedModule module, bool isOn) =>
      _change(() => _replace(module.copyWith(isOn: isOn)));

  /// Puts the module at [from] where the one at [to] is.
  Future<void> move(int from, int to) =>
      _change(() => modules.insert(to, modules.removeAt(from)));

  /// Tries what was [entered] for a module that isn't added yet, or signs in
  /// again. Returns the account. Fails with a [ModuleDoubt] when the server
  /// needs [trust], unless it has got that before.
  Future<Map<String, String>> trySignIn(
      ModuleDefinition module, Map<String, String> entered,
      {ModuleTrust? trust}) async {
    trust ??= ModuleTrust.of(moduleWith(module.id)?.account ?? const {});
    final account = await _clientOf(module, trust?.entry, isSigningIn: true)
        .signIn(entered);
    // A sign-in that asks nothing says nothing about whether it is right.
    if (module.signIn == null) {
      await _clientOf(module, account, isSigningIn: true)
          .find(module.testTitle);
    }
    return account;
  }

  Future<void> signIn(AddedModule module, Map<String, String> entered,
      {ModuleTrust? trust}) async {
    final account =
        await trySignIn(module.definition, entered, trust: trust);
    final isKept = await _accounts.write(module.id, account);
    await _change(() => _replace(module.copyWith(
        account: () => account, isExpired: false, isKept: isKept)));
  }

  Future<void> signOut(AddedModule module) async {
    await _accounts.delete(module.id);
    await _change(() =>
        _replace(module.copyWith(account: () => null, isExpired: false)));
  }

  /// Goes the whole way to a video and says what came of it.
  Future<String> test(AddedModule module) => _asking(module, (client) async {
        final title = module.definition.testTitle;
        final shows = await client.find(title);
        if (shows.isEmpty) {
          return title.isEmpty
              ? 'The server answers, but it has no shows yet'
              : 'The server answers, but has nothing called “$title” to try';
        }
        for (final show in shows.take(3)) {
          final episodes = await client.episodesOf(show);
          if (episodes.isEmpty) continue;
          await client.play(show, episodes.first);
          return switch (episodes.length) {
            _ when show.isFilm => 'It works, and has “${show.title}”',
            1 => 'It works, and has an episode of “${show.title}”',
            final count =>
              'It works, and has $count episodes of “${show.title}”',
          };
        }
        return 'The server answers, but “${shows.first.title}” has no episodes';
      });

  /// Notices when a server has forgotten who is signed in.
  Future<T> _asking<T>(
      AddedModule module, Future<T> Function(ModuleClient client) ask) async {
    try {
      return await ask(_clientOf(module.definition, module.account));
    } on ModuleFailure catch (failure) {
      if (failure.needsSignIn && !module.isExpired) {
        final now = moduleWith(module.id);
        if (now != null && now.account == module.account) {
          _replace(now.copyWith(isExpired: true));
        }
      }
      rethrow;
    }
  }

  /// Looks for newer versions, at most once an hour.
  Future<void> lookForUpdates() async {
    final now = DateTime.now();
    if (_lookedForUpdates case final last?
        when now.difference(last) < const Duration(hours: 1)) {
      return;
    }
    _lookedForUpdates = now;
    await Future.wait([
      for (final module in modules)
        if (module.link case final link?) _lookForUpdate(module, link),
    ]);
  }

  Future<void> _lookForUpdate(AddedModule module, Uri link) async {
    try {
      final found = await open(link);
      if (found is! FoundModule ||
          found.module.id != module.id ||
          !isNewerVersion(found.module.version, module.definition.version)) {
        return;
      }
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
      // A server that didn't answer may do so the next time.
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

  Future<ShowSearch> _search(BangumiItem show) async {
    final asked = [
      for (final module in modules)
        if (module.isReady) module,
    ];
    if (asked.isEmpty || isNowhere(show.id)) return const ShowSearch();
    final wanted = WantedShow(show, episodes: await _knownOf(show));
    if (await _chosen(show.id, asked, wanted) case final source?) {
      return ShowSearch(source: source);
    }
    // All at once, but the first in the list that has it is the one.
    final answers = [for (final module in asked) _askFor(module, wanted)];
    final problems = <(AddedModule, ModuleFailure)>[];
    var hasCandidates = false;
    for (final (i, module) in asked.indexed) {
      final answer = await answers[i];
      if (answer.listing case final listing?) {
        return ShowSearch(
            source: ModuleSource(module, listing), problems: problems);
      }
      hasCandidates |= answer.hasCandidates;
      if (answer.failure case final failure?) problems.add((module, failure));
    }
    return ShowSearch(hasCandidates: hasCandidates, problems: problems);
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

  Future<
      ({
        ModuleListing? listing,
        bool hasCandidates,
        ModuleFailure? failure,
      })> _askFor(AddedModule module, WantedShow wanted) async {
    final found = <String, ModuleShow>{};
    ModuleListing? listing;
    ModuleFailure? failure;
    try {
      await _asking(module, (client) async {
        for (final title in wanted.searches) {
          final shows = await client.find(title, year: wanted.year);
          final fresh = [
            for (final show in shows)
              if (!found.containsKey(show.id)) show,
          ];
          for (final show in fresh) {
            found[show.id] = show;
          }
          // Some servers have one list and don't look for anything in it.
          if (fresh.isEmpty && shows.isNotEmpty) break;
          for (final show in _bestOf(fresh, wanted).take(3)) {
            if (wanted.fitOf(show) == Fit.other) break;
            final tried = wanted.listing(show, await client.episodesOf(show));
            if (tried.isSure) {
              listing = tried;
              return;
            }
          }
        }
      });
    } on ModuleFailure catch (e) {
      failure = e;
    } catch (e, stackTrace) {
      // One module that misbehaves must not stop the others.
      KazumiLogger().e('ModulesController: ${module.id} failed',
          error: e, stackTrace: stackTrace);
      failure = const ModuleFailure('The module doesn\'t work with this '
          'server');
    }
    return (
      listing: listing,
      hasCandidates:
          found.values.any((show) => wanted.fitOf(show) != Fit.other),
      failure: failure,
    );
  }

  static List<ModuleShow> _bestOf(
      Iterable<ModuleShow> shows, WantedShow wanted) {
    final byFit = {for (final show in shows) show: wanted.fitOf(show).index};
    // Those that fit the same stay in the order of the server.
    return [
      for (final fit in Fit.values)
        for (final show in shows)
          if (byFit[show] == fit.index) show,
    ];
  }

  /// What could be [show] in a module, the best first. With a [title] somebody
  /// has typed it goes by that.
  Future<List<ModuleShow>> candidates(AddedModule module, BangumiItem show,
          {String? title}) =>
      _asking(module, (client) async {
        final wanted = WantedShow(show);
        final found = <String, ModuleShow>{};
        for (final name in title == null ? wanted.searches : [title]) {
          final before = found.length;
          final shows =
              await client.find(name, year: title == null ? wanted.year : null);
          for (final show in shows) {
            found.putIfAbsent(show.id, () => show);
          }
          // See [_askFor].
          if (found.length == before && shows.isNotEmpty) break;
        }
        if (title == null) return _bestOf(found.values, wanted);
        // A server that has one list for everything doesn't look for it.
        final typed = ShowName(title).whole;
        bool hasIt(ModuleShow show) => [show.title, show.originalTitle]
            .any((name) => ShowName(name).whole.contains(typed));
        return [
          ...found.values.where(hasIt),
          ...found.values.whereNot(hasIt),
        ];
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
    return module == null || !module.isReady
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

  /// Asks for the address of an episode. It is only good for a while, so it is
  /// never kept.
  Future<ModuleStream> play(BangumiItem show, int episode) async {
    final known = sourceOf(show.id);
    ModuleFailure? failure;
    if (known?.listing.episodes[episode] != null) {
      try {
        return await _play(show.id, known!, episode);
      } on ModuleFailure catch (e) {
        if (!e.isMissing) rethrow;
        // The library has changed since somebody looked.
        failure = e;
        _searches.remove(show.id);
      }
    }
    final search = await this.search(show);
    final source = search.source;
    final found = source?.listing.episodes[episode];
    if (source == null ||
        found == null ||
        failure != null &&
            found.id == known?.listing.episodes[episode]?.id) {
      throw search.problems.firstOrNull?.$2 ??
          failure ??
          ModuleFailure('Episode $episode has no video yet');
    }
    return _play(show.id, source, episode);
  }

  Future<ModuleStream> _play(
      int showId, ModuleSource source, int episode) async {
    final ModuleSource(:module, :listing) = source;
    final ModuleStream stream;
    try {
      stream = await _asking(moduleWith(module.id) ?? module,
          (client) => client.play(listing.show, listing.episodes[episode]!));
    } on ModuleFailure catch (failure) {
      if (!failure.isMissing) rethrow;
      throw ModuleFailure(
          '${module.name} doesn\'t have episode $episode any more',
          isMissing: true);
    }
    unawaited(_remember(showId, source));
    return stream;
  }
}

extension on Uri {
  /// An empty text is a valid address, but not one of anything.
  Uri? get orNull => host.isEmpty ? null : this;
}
