import 'dart:convert';
import 'dart:io';

import 'package:kazumi/services/logging/logger.dart';
import 'package:path_provider/path_provider.dart';

/// A list of shows as AniList sent it, and when that was.
class KeptList {
  const KeptList(this.shows, this.at, {this.madeFor = const []});

  final List<Object?> shows;
  final DateTime at;

  /// The watched shows that recommendations were made from.
  final List<int> madeFor;
}

/// Keeps Discover's lists on the phone, so that the app opens with shows in it
/// instead of a wait, with or without a connection.
///
/// They lie where iOS may clear them when it runs out of room, since all that
/// costs is one wait.
class DiscoverStore {
  DiscoverStore() : _folder = getApplicationCacheDirectory;

  /// Keeps the lists in another place, for tests.
  DiscoverStore.at(Directory folder) : _folder = (() async => folder);

  final Future<Directory> Function() _folder;
  final Map<String, KeptList> _ready = {};

  /// Reads the lists called [names] ahead, so that they are there at once when
  /// the page is built.
  Future<void> prepare(Iterable<String> names) async {
    await Future.wait([
      for (final name in names)
        read(name).then((list) {
          if (list != null) _ready[name] = list;
        }),
    ]);
  }

  /// A list that was read ahead.
  KeptList? operator [](String name) => _ready[name];

  Future<File> _file(String name) async =>
      File('${(await _folder()).path}/discover/$name.json');

  /// Null when there is none, or none that can be read.
  Future<KeptList?> read(String name) async {
    try {
      final file = await _file(name);
      if (!await file.exists()) return null;
      if (jsonDecode(await file.readAsString())
          case {'at': final int at, 'shows': final List shows} && final kept) {
        return KeptList(
          shows,
          DateTime.fromMillisecondsSinceEpoch(at),
          madeFor: [
            ...(kept['madeFor'] as List? ?? const []).whereType<int>(),
          ],
        );
      }
    } catch (e) {
      KazumiLogger().w('Discover: couldn\'t read the kept list', error: e);
    }
    return null;
  }

  Future<void> write(String name, KeptList list) async {
    if (_ready.containsKey(name)) _ready[name] = list;
    try {
      final file = await _file(name);
      await file.parent.create(recursive: true);
      // Only a finished file takes the place of the one before.
      final draft = File('${file.path}.new');
      await draft.writeAsString(jsonEncode({
        'at': list.at.millisecondsSinceEpoch,
        'shows': list.shows,
        if (list.madeFor.isNotEmpty) 'madeFor': list.madeFor,
      }));
      await draft.rename(file.path);
    } catch (e) {
      KazumiLogger().w('Discover: couldn\'t keep a list', error: e);
    }
  }
}
