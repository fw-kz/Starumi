import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/request/config/api_endpoints.dart';
import 'package:kazumi/request/core/network_config.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/modules/module_credentials.dart';
import 'package:kazumi/services/modules/module_error.dart';
import 'package:kazumi/services/modules/module_http_client.dart';
import 'package:kazumi/services/modules/module_models.dart';
import 'package:kazumi/services/modules/module_repository.dart';
import 'package:kazumi/services/modules/module_service.dart';
import 'package:kazumi/services/modules/module_trust.dart';
import 'package:kazumi/services/modules/repo_loader.dart';
import 'package:kazumi/services/modules/show_matcher.dart';
import 'package:kazumi/services/show_details_service.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:mobx/mobx.dart';
import 'package:path_provider/path_provider.dart';

part 'modules_controller.g.dart';

/// A module that somebody has added to the app.
class AddedModule {
  const AddedModule(
    this.state, {
    this.values = const {},
    this.isSignedIn = false,
    this.isComplete = true,
    this.isExpired = false,
    this.isKept = true,
  });

  final InstalledModuleState state;

  /// What was entered for it, without the secrets.
  final Map<String, String> values;

  /// Whether anything was entered.
  final bool isSignedIn;

  /// Whether everything was entered that it needs.
  final bool isComplete;

  /// Whether the server doesn't accept that any more.
  final bool isExpired;

  /// Whether the secrets are still there the next time the app opens.
  final bool isKept;

  StarumiModule get module => state.module;
  String get id => module.id;
  String get name => module.name;
  bool get isOn => state.enabled;

  /// Where newer versions are. Null for a module from a file.
  String? get link => module.sourceUrl;

  bool get needsSignIn => !isComplete || isExpired;
  bool get isReady => isOn && !needsSignIn;

  AddedModule copyWith({InstalledModuleState? state, bool? isExpired}) =>
      AddedModule(
        state ?? this.state,
        values: values,
        isSignedIn: isSignedIn,
        isComplete: isComplete,
        isExpired: isExpired ?? this.isExpired,
        isKept: isKept,
      );
}

/// What somebody has entered, the way it is kept.
typedef SignIn = ({Map<String, String> values, ModuleTrust? trust});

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
  final List<(AddedModule, ModuleException)> problems;
}

/// What the modules had of the shows that were played.
class ListingStore {
  const ListingStore();

  static String _keyOf(int showId) => 'listing $showId';

  String? read(int showId) => GStorage.modules.get(_keyOf(showId));
  Future<void> write(int showId, String? text) => text == null
      ? GStorage.modules.delete(_keyOf(showId))
      : GStorage.modules.put(_keyOf(showId), text);

  /// The ids of all of them.
  List<int> get shows => [
        for (final key in GStorage.modules.keys)
          if ('$key'.split(' ') case ['listing', final id]) int.parse(id),
      ];

  /// Whether Starumi 0.8.3 has left modules. Nobody can read them here, but
  /// they are there again for whoever goes back to it.
  bool get hasOlderModules => GStorage.modules.containsKey('state');
}

/// What somebody has just entered, before it is kept.
class _Entered extends ModuleCredentialsStore {
  _Entered(this._values);

  final Map<String, String> _values;

  @override
  Future<String?> readSecret({
    required String moduleId,
    required String fieldKey,
  }) async =>
      _values[fieldKey];
}

/// A module that is being asked.
class _Asked {
  const _Asked(this._service, this._module, this._values);

  final ModuleService _service;
  final StarumiModule _module;
  final Map<String, String> _values;

  Future<List<RemoteShowMatch>> find(String title, {int? year}) =>
      _service.searchShows(
        module: _module,
        nonSecretValues: _values,
        query: title,
        year: year,
      );

  /// Whatever there is. Most servers show all they have when nobody says what
  /// to look for. The others get a letter that many names have.
  Future<List<RemoteShowMatch>> findAny() async {
    try {
      final shows = await find('');
      if (shows.isNotEmpty) return shows;
    } on ModuleException catch (e) {
      if (!'${e.code}'.startsWith('http_')) rethrow;
    }
    return find('a');
  }

  /// With numbers. Libraries have no list of episodes for a film, which is one
  /// itself then.
  Future<List<RemoteEpisodeItem>> episodesOf(
    RemoteShowMatch show, {
    required bool mayBeFilm,
  }) async {
    var episodes = const <RemoteEpisodeItem>[];
    try {
      episodes = await _service.listEpisodes(
        module: _module,
        nonSecretValues: _values,
        showId: show.showId,
      );
    } on ModuleException catch (e) {
      if (!mayBeFilm || !'${e.code}'.startsWith('http_')) rethrow;
    }
    return episodes.isEmpty && mayBeFilm
        ? [
            RemoteEpisodeItem(
              episodeId: show.showId,
              title: show.title,
              episodeNumber: 1,
            ),
          ]
        : numbered(episodes);
  }

  Future<ResolvedModuleStream> play(
    RemoteShowMatch show,
    RemoteEpisodeItem episode,
  ) async =>
      _service.locateStream(
        module: _module,
        nonSecretValues: _values,
        stream: await _service.resolveStream(
          module: _module,
          nonSecretValues: _values,
          showId: show.showId,
          episodeId: episode.episodeId,
        ),
      );
}

class ModulesController = _ModulesController with _$ModulesController;

/// The modules people have added, and what they find for a show.
abstract class _ModulesController with Store {
  _ModulesController({
    Future<ModuleStateStore> Function(ModuleCredentialsStore credentials)
        openStore = _openStore,
    ModuleCredentialsStore? credentials,
    ModuleHttpClient? http,
    ListingStore listings = const ListingStore(),
    Future<List<EpisodeInfo>> Function(int showId, {int? total}) detailsOf =
        ShowDetailsService.episodes,
  })  : _open = openStore,
        _credentials = credentials ?? ModuleCredentialsStore(),
        _http = http ?? ModuleHttpClient(createClient: _createClient),
        _listings = listings,
        _detailsOf = detailsOf;

  static Future<ModuleStateStore> _openStore(
          ModuleCredentialsStore credentials) async =>
      ModuleStateStore(
        storageDir: await getApplicationSupportDirectory(),
        credentials: credentials,
      );

  /// The proxy's own certificate would do in the rest of the app. What people
  /// sign in with only goes where the certificate is right.
  static HttpClient _createClient() => NetworkConfig.fromSettings()
      .copyWith(allowBadCertificates: false)
      .createHttpClient()
    ..userAgent = 'Starumi/${ApiEndpoints.version}';

  final Future<ModuleStateStore> Function(ModuleCredentialsStore) _open;
  final ModuleCredentialsStore _credentials;
  final ModuleHttpClient _http;
  final ListingStore _listings;
  final Future<List<EpisodeInfo>> Function(int showId, {int? total})
      _detailsOf;

  late final _service = ModuleService(http: _http, credentials: _credentials);
  late final _loader = RepoLoader(http: _http);
  late final ModuleStateStore _store;

  /// In the order in which they are asked.
  final modules = ObservableList<AddedModule>();
  final repositories = ObservableList<SavedRepository>();

  /// Where the shows play from that were looked for since the app started.
  final sources = ObservableMap<int, ModuleSource>();

  /// Newer versions, by the module.
  final updates = ObservableMap<String, StarumiModule>();

  /// The same from the last time they were played, for a show that nobody has
  /// looked for yet. Null when there is nothing.
  final _remembered = <int, ({String module, ModuleListing listing})?>{};

  final _searches = <int, ({DateTime at, Future<ShowSearch> result})>{};
  static const _searchLasts = Duration(minutes: 10);

  DateTime? _lookedForUpdates;

  /// Whether there is any point in asking.
  bool get canPlay => modules.any((module) => module.isReady);

  /// A module whose server doesn't accept the sign-in any more.
  AddedModule? get signedOut => modules
      .where((module) => module.isOn && module.isExpired)
      .firstOrNull;

  Future<void> init() async {
    _store = await _open(_credentials);
    var isKnown = true;
    try {
      isKnown = await _store.load();
    } catch (e) {
      KazumiLogger()
          .e('ModulesController: failed to read the modules', error: e);
    }
    // The Keychain outlives the app. After a new start nothing in there belongs
    // to a module any more.
    if (!isKnown && !_listings.hasOlderModules) await _credentials.deleteAll();
    final read = [
      for (final state in _store.modules) await _described(state),
    ];
    runInAction(() {
      modules
        ..clear()
        ..addAll(read);
      repositories
        ..clear()
        ..addAll(_store.repositories);
    });
  }

  /// The module with what was entered for it.
  Future<AddedModule> _described(InstalledModuleState state) async {
    final values = _store.nonSecretConfigFor(state.module.id);
    var isComplete = true;
    try {
      await _service.resolveValues(state.module, values);
    } on ModuleException {
      isComplete = false;
    }
    return AddedModule(
      state,
      values: values,
      isSignedIn: _store.hasConfigFor(state.module.id),
      isComplete: isComplete,
      isKept: _credentials.keepsSecretsOf(state.module.id),
    );
  }

  AddedModule? moduleWith(String id) =>
      modules.where((module) => module.id == id).firstOrNull;

  /// Whether the module that a list speaks of is there. Not every list says
  /// which id it has.
  bool has(ModuleRepoEntry entry) => entry.id.isEmpty
      ? modules.any((module) => module.link == RepoLoader.fileOf(entry.url))
      : moduleWith(entry.id) != null;

  /// The store takes a change over at once, and writes it down after that.
  /// Whatever was found may be different from then on.
  @action
  Future<void> _change(Future<void> Function() change) {
    final saved = change();
    final before = {for (final module in modules) module.id: module};
    modules
      ..clear()
      ..addAll([
        for (final state in _store.modules)
          before[state.module.id]?.copyWith(state: state) ??
              AddedModule(state),
      ]);
    repositories
      ..clear()
      ..addAll(_store.repositories);
    _forgetSearches();
    return saved;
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

  /// Looks at what is entered for a module now.
  Future<void> _describeAgain(String id) async {
    final state =
        _store.modules.where((state) => state.module.id == id).firstOrNull;
    if (state != null) _replace(await _described(state));
  }

  /// Reads what is at a link that somebody has typed: a [StarumiModule], or a
  /// [ModuleRepositoryManifest].
  Future<Object> open(String typed) async =>
      _loader.load('${ModuleHttpClient.readLink(typed)}');

  /// The same for what is in a file.
  Future<Object> read(List<int> bytes) async =>
      _loader.parse(await ModuleHttpClient.parseJsonObject(bytes));

  /// Adds [module] with what was entered for it. It takes the place of the same
  /// module when that is already there, but gets nothing that was meant for the
  /// other.
  Future<void> add(StarumiModule module, {SignIn? signIn}) async {
    await _store.forgetAuthValues(module.id);
    if (signIn != null) await _keep(module, signIn);
    final described = await _described(InstalledModuleState(module: module));
    final saved = _change(() => _store.addOrUpdateModule(module));
    // It is still off if the one before was.
    _replace(described.copyWith(state: moduleWith(module.id)!.state));
    runInAction(() => updates.remove(module.id));
    await saved;
  }

  Future<void> _keep(StarumiModule module, SignIn signIn) =>
      _store.saveAuthValues(
        module: module,
        values: signIn.values,
        trust: signIn.trust,
      );

  /// Adds what [list] has and the app doesn't, and returns why that didn't work
  /// for some. People sign in to them afterwards, on the page of each.
  Future<Map<ModuleRepoEntry, ModuleException>> addAll(
      ModuleRepositoryManifest list) async {
    final wanted = [
      for (final entry in list.modules)
        if (!has(entry)) entry,
    ];
    final files = <ModuleRepoEntry, StarumiModule>{};
    final problems = <ModuleRepoEntry, ModuleException>{};
    Future<void> read(ModuleRepoEntry entry) async {
      try {
        files[entry] = await openEntry(entry);
      } on ModuleException catch (e) {
        problems[entry] = e;
      }
    }

    // A few at a time, since a list can be long.
    for (final some in wanted.slices(4)) {
      await Future.wait(some.map(read));
    }
    // In the order of the list, whichever came first.
    for (final entry in wanted) {
      final module = files[entry];
      if (module != null && moduleWith(module.id) == null) await add(module);
    }
    return problems;
  }

  /// Reads the file of a module that is in a list.
  Future<StarumiModule> openEntry(ModuleRepoEntry entry) async {
    final module = await _loader.fetchModuleFromUrl(entry.url);
    if (entry.id.isNotEmpty && module.id != entry.id) {
      throw ModuleException('The list calls it “${entry.id}”, but it is '
          '“${module.id}”.');
    }
    return module;
  }

  /// Takes the newer version of [module]. When it wants to sign in differently
  /// or somewhere else, it doesn't get what was entered for the old one.
  Future<void> update(AddedModule module) async {
    final fresh = updates[module.id];
    if (fresh == null) return;
    String accountOf(StarumiModule module) => jsonEncode([
          module.source.defaultBaseUrl,
          module.source.allowCustomBaseUrl,
          module.auth.toJson(),
        ]);
    if (accountOf(fresh) != accountOf(module.module)) {
      await _store.forgetAuthValues(module.id);
    }
    await _change(() => _store.addOrUpdateModule(fresh));
    await _describeAgain(module.id);
    runInAction(() => updates.remove(module.id));
  }

  Future<void> remove(AddedModule module) async {
    runInAction(() => updates.remove(module.id));
    await _change(() => _store.removeModule(module.id));
    for (final show in _listings.shows) {
      if (_recall(show)?.module == module.id) await _forget(show);
    }
  }

  Future<void> setOn(AddedModule module, bool isOn) =>
      _change(() => _store.setEnabled(module.id, isOn));

  /// Puts the module at [from] where the one at [to] is.
  Future<void> move(int from, int to) =>
      _change(() => _store.reorder(from, from < to ? to + 1 : to));

  /// Tries what was [entered] for a module that isn't added yet, or signs in
  /// again. Fails with a [ModuleDoubt] when the server needs [trust], unless it
  /// has got that before.
  Future<SignIn> trySignIn(
    StarumiModule module,
    Map<String, String> entered, {
    ModuleTrust? trust,
  }) async {
    trust ??= ModuleTrust.of(_store.nonSecretConfigFor(module.id));
    final values = <String, String>{};
    for (final field in module.askedFields) {
      var value = (entered[field.key] ?? '').trim();
      if (value.isEmpty && field.required) {
        throw ModuleException('Fill in “${field.label}”.');
      }
      if (field.key == ModuleAuthField.baseUrl && value.isNotEmpty) {
        value = ModuleHttpClient.serverAddress(value, trust: trust);
      }
      values[field.key] = value;
    }
    final address = Uri.tryParse(values[ModuleAuthField.baseUrl] ?? '');
    if (address == null || !(trust?.goesFor(address) ?? false)) trust = null;
    try {
      await _Asked(
        ModuleService(http: _http.signingIn(), credentials: _Entered(values)),
        module,
        {...values, ...?trust?.entry},
      ).findAny();
    } on ModuleException catch (e) {
      if (!e.isMissing && e.code != ModuleErrors.invalidJson.code) rethrow;
      throw const ModuleException('The server answers, but not in the way the '
          'module expects. Check its address.');
    }
    return (values: values, trust: trust);
  }

  Future<void> signIn(
    AddedModule module,
    Map<String, String> entered, {
    ModuleTrust? trust,
  }) async {
    final signIn = await trySignIn(module.module, entered, trust: trust);
    await _keep(module.module, signIn);
    await _describeAgain(module.id);
  }

  Future<void> signOut(AddedModule module) async {
    await _store.forgetAuthValues(module.id);
    await _describeAgain(module.id);
  }

  /// Goes the whole way to a video and says what came of it.
  Future<String> test(AddedModule module) => _asking(module, (asked) async {
        final shows = await asked.findAny();
        if (shows.isEmpty) {
          return 'The server answers, but it found nothing to try.';
        }
        ModuleException? missing;
        for (final show in shows.take(3)) {
          final episodes = await asked.episodesOf(show, mayBeFilm: true);
          if (episodes.isEmpty) continue;
          try {
            await asked.play(show, episodes.first);
          } on ModuleException catch (e) {
            if (!e.isMissing) rethrow;
            missing = e;
            continue;
          }
          return switch (episodes) {
            [final film] when film.episodeId == show.showId =>
              'It works, and has “${show.title}”.',
            [_] => 'It works, and has an episode of “${show.title}”.',
            _ => 'It works, and has ${episodes.length} episodes of '
                '“${show.title}”.',
          };
        }
        throw missing ??
            ModuleException('The server answers, but “${shows.first.title}” '
                'has no episodes.');
      });

  /// Notices when a server doesn't accept the sign-in any more.
  Future<T> _asking<T>(
      AddedModule module, Future<T> Function(_Asked asked) ask) async {
    try {
      return await ask(_Asked(_service, module.module, module.values));
    } on ModuleException catch (e) {
      if (e.needsSignIn && !module.isExpired) {
        final now = moduleWith(module.id);
        if (now != null && identical(now.values, module.values)) {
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

  Future<void> _lookForUpdate(AddedModule module, String link) async {
    try {
      final fresh = await _loader.fetchModuleFromUrl(link);
      if (fresh.id != module.id ||
          !RepoLoader.isNewer(fresh.version, module.module.version)) {
        return;
      }
      runInAction(() => updates[module.id] = fresh);
    } on ModuleException {
      // There is always another time.
    }
  }

  /// Reads a list again that was added before.
  Future<ModuleRepositoryManifest> openRepository(SavedRepository repository) =>
      _loader.loadRepository(repository.url);

  /// A list from a file has no place to come back to.
  Future<void> addRepository(ModuleRepositoryManifest list) async {
    final url = list.url;
    if (url == null) return;
    await _change(() => _store.addRepository(
        SavedRepository(url: url, name: list.name, author: list.author)));
  }

  Future<void> removeRepository(String url) =>
      _change(() => _store.removeRepository(url));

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
    final problems = <(AddedModule, ModuleException)>[];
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

  static String _keyOf(int showId) => 'anilist:$showId';

  /// Null when nothing was chosen or it isn't there any more.
  Future<ModuleSource?> _chosen(
      int showId, List<AddedModule> asked, WantedShow wanted) async {
    final choice = _store.bindingForShow(_keyOf(showId));
    final show = choice?.show;
    if (choice == null || show == null) return null;
    final module =
        asked.where((module) => module.id == choice.moduleId).firstOrNull;
    if (module == null) return null;
    try {
      final episodes = await _asking(module,
          (asked) => asked.episodesOf(show, mayBeFilm: wanted.mayBeFilm));
      final listing = wanted.listing(show, episodes,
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
        ModuleException? failure,
      })> _askFor(AddedModule module, WantedShow wanted) async {
    final found = <String, RemoteShowMatch>{};
    ModuleListing? listing;
    ModuleException? failure;
    try {
      await _asking(module, (asked) async {
        for (final title in wanted.searches) {
          final shows = await asked.find(title, year: wanted.seriesYear);
          final fresh = [
            for (final show in shows)
              if (!found.containsKey(show.showId)) show,
          ];
          for (final show in fresh) {
            found[show.showId] = show;
          }
          // Some servers have one list and don't look for anything in it.
          if (fresh.isEmpty && shows.isNotEmpty) break;
          for (final show in _bestOf(fresh, wanted).take(3)) {
            if (wanted.fitOf(show) == Fit.other) break;
            final tried = wanted.listing(show,
                await asked.episodesOf(show, mayBeFilm: wanted.mayBeFilm));
            if (tried.isSure) {
              listing = tried;
              return;
            }
          }
        }
      });
    } on ModuleException catch (e) {
      failure = e;
    } catch (e, stackTrace) {
      // One module that misbehaves must not stop the others.
      KazumiLogger().e('ModulesController: ${module.id} failed',
          error: e, stackTrace: stackTrace);
      failure =
          const ModuleException('The module doesn\'t work with this server.');
    }
    return (
      listing: listing,
      hasCandidates:
          found.values.any((show) => wanted.fitOf(show) != Fit.other),
      failure: failure,
    );
  }

  static List<RemoteShowMatch> _bestOf(
      Iterable<RemoteShowMatch> shows, WantedShow wanted) {
    final byFit = {for (final show in shows) show: wanted.fitOf(show)};
    final ranked = {
      ...ModuleService.rankMatches(
        shows.toList(),
        targetTitle: wanted.show.title,
        targetYear: wanted.year,
      ),
      ...shows,
    };
    return [
      for (final fit in Fit.values)
        for (final show in ranked)
          if (byFit[show] == fit) show,
    ];
  }

  /// What could be [show] in a module, the best first. With a [title] somebody
  /// has typed it goes by that.
  Future<List<RemoteShowMatch>> candidates(
          AddedModule module, BangumiItem show, {String? title}) =>
      _asking(module, (asked) async {
        final wanted = WantedShow(show);
        final found = <String, RemoteShowMatch>{};
        for (final name in title == null ? wanted.searches : [title]) {
          final before = found.length;
          final shows = await asked.find(name,
              year: title == null ? wanted.seriesYear : null);
          for (final show in shows) {
            found.putIfAbsent(show.showId, () => show);
          }
          // See [_askFor].
          if (found.length == before && shows.isNotEmpty) break;
        }
        if (title == null) return _bestOf(found.values, wanted);
        // A server that has one list for everything doesn't look for it.
        final typed = ShowName(title).whole;
        bool hasIt(RemoteShowMatch show) => [show.title, show.originalTitle]
            .any((name) => ShowName(name).whole.contains(typed));
        return [
          ...found.values.where(hasIt),
          ...found.values.whereNot(hasIt),
        ];
      });

  /// The seasons of [found] with the number of their episodes. Empty when it is
  /// clear which of them is [show].
  Future<Map<int?, int>> seasonsToChoose(
          BangumiItem show, AddedModule module, RemoteShowMatch found) =>
      _asking(module, (asked) async {
        final wanted = WantedShow(show, episodes: await _knownOf(show));
        final episodes =
            await asked.episodesOf(found, mayBeFilm: wanted.mayBeFilm);
        if (episodes.isEmpty) {
          throw ModuleException('“${found.title}” has no episodes.');
        }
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
    RemoteShowMatch found, {
    int? season,
  }) =>
      _choose(
        show,
        SavedShowBinding(
          showKey: _keyOf(show.id),
          moduleId: module.id,
          remoteShowId: found.showId,
          show: found,
          season: season,
        ),
      );

  /// Whether somebody has said that none of the modules has a show.
  bool isNowhere(int showId) =>
      _store.bindingForShow(_keyOf(showId))?.isNowhere ?? false;

  /// Remembers that none of the modules has [show].
  Future<ShowSearch> chooseNone(BangumiItem show) =>
      _choose(show, SavedShowBinding.nowhere(_keyOf(show.id)));

  Future<ShowSearch> _choose(BangumiItem show, SavedShowBinding choice) async {
    final saved = _store.saveShowBinding(choice);
    _searches.remove(show.id);
    await saved;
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
    final text = _listings.read(showId);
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
    if (_listings.read(showId) == text) return;
    _remembered[showId] = (module: source.module.id, listing: source.listing);
    await _listings.write(showId, text);
  }

  Future<void> _forget(int showId) async {
    _remembered[showId] = null;
    if (_listings.read(showId) != null) await _listings.write(showId, null);
  }

  /// Asks for the address of an episode. It is only good for a while, so it is
  /// never kept.
  Future<ResolvedModuleStream> play(BangumiItem show, int episode) async {
    final known = sourceOf(show.id);
    ModuleException? failure;
    if (known?.listing.episodes[episode] != null) {
      try {
        return await _play(show.id, known!, episode);
      } on ModuleException catch (e) {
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
            found.episodeId == known?.listing.episodes[episode]?.episodeId) {
      throw search.problems.firstOrNull?.$2 ??
          failure ??
          ModuleException('Episode $episode has no video yet.');
    }
    return _play(show.id, source, episode);
  }

  Future<ResolvedModuleStream> _play(
      int showId, ModuleSource source, int episode) async {
    final ModuleSource(:module, :listing) = source;
    final ResolvedModuleStream stream;
    try {
      stream = await _asking(moduleWith(module.id) ?? module,
          (asked) => asked.play(listing.show, listing.episodes[episode]!));
    } on ModuleException catch (failure) {
      if (!failure.isMissing) rethrow;
      throw ModuleException(
        '${module.name} doesn\'t have episode $episode any more.',
        code: failure.code,
      );
    }
    unawaited(_remember(showId, source));
    return stream;
  }
}
