import 'dart:async';
import 'dart:convert';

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
  });

  final ModuleDefinition definition;

  /// Where newer versions are. Null for a module from a file.
  final Uri? link;
  final bool isOn;

  /// What came of signing in. Null when nobody is signed in.
  final Map<String, String>? account;

  /// Whether the server doesn't accept [account] any more.
  final bool isExpired;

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
  }) =>
      AddedModule(
        definition ?? this.definition,
        link: link ?? this.link,
        isOn: isOn ?? this.isOn,
        account: account == null ? this.account : account(),
        isExpired: isExpired ?? this.isExpired,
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
    this.found = const [],
    this.problems = const [],
  });

  /// Null when none of them surely has it.
  final ModuleSource? source;

  /// What else could be the show, the best of each module first.
  final List<(AddedModule, ModuleShow)> found;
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

  /// What people have chosen for a show, by its id.
  final _choices = <int, ({String module, ModuleShow show, int? season})>{};

  final _searches = <int, ({DateTime at, Future<ShowSearch> result})>{};
  static const _searchLasts = Duration(minutes: 10);

  String _device = '';
  DateTime? _lookedForUpdates;

  /// Whether there is any point in asking.
  bool get canPlay => modules.any((module) => module.isReady);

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
        if (id is! int || module is! String || show == null) continue;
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
              'module': value.module,
              'show': value.show.toJson(),
              'season': ?value.season,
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

  ModuleClient _clientOf(ModuleDefinition module,
      [Map<String, String>? account]) {
    if (_device.isEmpty) _device = HistorySyncDevice.generateDeviceId();
    return ModuleClient(module,
        server: _server, device: _device, account: account ?? const {});
  }

  /// Reads what is at [address].
  Future<FoundFile> open(Uri address) async {
    await _server.addresses.check(address);
    return ModuleLink(_server).open(address);
  }

  /// Adds what [found] describes, with the [account] of a sign-in. It takes the
  /// place of the same module when that is already there.
  Future<void> add(FoundModule found, {Map<String, String>? account}) async {
    final definition = found.module;
    if (account != null) await _accounts.write(definition.id, account);
    await _change(() {
      final known = moduleWith(definition.id);
      final module = AddedModule(definition,
          link: found.address, isOn: true, account: account);
      if (known == null) {
        modules.add(module);
      } else {
        modules[modules.indexOf(known)] = module;
      }
      updates.remove(definition.id);
    });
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
      _choices.removeWhere((_, choice) => choice.module == module.id);
    });
  }

  Future<void> setOn(AddedModule module, bool isOn) =>
      _change(() => _replace(module.copyWith(isOn: isOn)));

  /// Puts the module at [from] where the one at [to] is.
  Future<void> move(int from, int to) =>
      _change(() => modules.insert(to, modules.removeAt(from)));

  /// Tries what was [entered] for a module that isn't added yet, or signs in
  /// again. Returns the account.
  Future<Map<String, String>> trySignIn(
      ModuleDefinition module, Map<String, String> entered) async {
    final account = await _clientOf(module).signIn(entered);
    // A sign-in that asks nothing says nothing about whether it is right.
    if (module.signIn == null) {
      await _clientOf(module, account).find(_somethingOf(module));
    }
    return account;
  }

  Future<void> signIn(AddedModule module, Map<String, String> entered) async {
    final account = await trySignIn(module.definition, entered);
    await _accounts.write(module.id, account);
    await _change(() =>
        _replace(module.copyWith(account: () => account, isExpired: false)));
  }

  Future<void> signOut(AddedModule module) async {
    await _accounts.delete(module.id);
    await _change(() => _replace(module.copyWith(account: () => null)));
  }

  static String _somethingOf(ModuleDefinition module) =>
      module.testTitle.isEmpty ? 'a' : module.testTitle;

  /// Goes the whole way to a video and says what came of it.
  Future<String> test(AddedModule module) => _asking(module, (client) async {
        final title = _somethingOf(module.definition);
        final shows = await client.find(title);
        if (shows.isEmpty) {
          return 'The server answers, but has nothing called “$title” to try';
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
        if (found.problems.isEmpty && _remembered[show.id] != null) {
          _remembered[show.id] = null;
          unawaited(_store.writeShow(show.id, null));
        }
      });
    }));
    return result;
  }

  Future<ShowSearch> _search(BangumiItem show) async {
    final asked = [
      for (final module in modules)
        if (module.isReady) module,
    ];
    if (asked.isEmpty) return const ShowSearch();
    final details = await _detailsOf(show.id, total: show.episodeCount)
        .timeout(const Duration(seconds: 5), onTimeout: () => const [])
        .catchError((_) => const <EpisodeInfo>[]);
    final wanted = WantedShow(show, episodes: details);
    if (await _chosen(show.id, asked, wanted) case final source?) {
      return ShowSearch(source: source);
    }
    final answers = await Future.wait([
      for (final module in asked) _askFor(module, wanted),
    ]);
    ModuleSource? source;
    for (final (i, answer) in answers.indexed) {
      if (answer.listing case final listing?) {
        source = ModuleSource(asked[i], listing);
        break;
      }
    }
    return ShowSearch(
      source: source,
      found: [
        for (final (i, answer) in answers.indexed)
          for (final show in answer.found) (asked[i], show),
      ],
      problems: [
        for (final (i, answer) in answers.indexed)
          if (answer.failure case final failure?) (asked[i], failure),
      ],
    );
  }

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
      final listing =
          wanted.listing(choice.show, episodes, season: choice.season);
      return listing.episodes.isEmpty ? null : ModuleSource(module, listing);
    } on ModuleFailure {
      return null;
    }
  }

  Future<
      ({
        List<ModuleShow> found,
        ModuleListing? listing,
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
      found: _bestOf(found.values, wanted),
      listing: listing,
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

  /// What a module finds for a name that somebody has typed.
  Future<List<ModuleShow>> find(AddedModule module, String title) =>
      _asking(module, (client) => client.find(title));

  /// The seasons of [show] with the number of their episodes, without the
  /// specials unless there is nothing else.
  Future<Map<int?, int>> seasonsOf(AddedModule module, ModuleShow show) =>
      _asking(module, (client) async {
        final counts = <int?, int>{};
        for (final episode in await client.episodesOf(show)) {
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
  }) async {
    _choices[show.id] = (module: module.id, show: found, season: season);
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

  /// The episodes of a show that a module has, in order.
  List<int> playableOf(int showId) =>
      (sourceOf(showId)?.listing.episodes.keys.toList() ?? [])..sort();

  /// Asks for the address of an episode. It is only good for a while, so it is
  /// never kept.
  Future<ModuleStream> play(BangumiItem show, int episode) async {
    final isKnown = sources[show.id] != null;
    try {
      return await _play(show.id, episode);
    } on ModuleFailure catch (failure) {
      // The library may have changed since the show was played the last time.
      if (isKnown || failure.needsSignIn) rethrow;
      final search = await this.search(show);
      if (search.source?.listing.episodes[episode] == null) rethrow;
      return _play(show.id, episode);
    }
  }

  Future<ModuleStream> _play(int showId, int episode) async {
    final source = sourceOf(showId);
    final wanted = source?.listing.episodes[episode];
    if (source == null || wanted == null) {
      throw ModuleFailure('Episode $episode has no video yet');
    }
    final stream = await _asking(moduleWith(source.module.id) ?? source.module,
        (client) => client.play(source.listing.show, wanted));
    unawaited(_remember(showId, source));
    return stream;
  }
}

extension on Uri {
  /// An empty text is a valid address, but not one of anything.
  Uri? get orNull => host.isEmpty ? null : this;
}
