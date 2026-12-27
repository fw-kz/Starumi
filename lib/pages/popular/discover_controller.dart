import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/pages/popular/discover_rows.dart';
import 'package:kazumi/pages/popular/discover_store.dart';
import 'package:kazumi/request/apis/anilist_api.dart';
import 'package:kazumi/request/clients/anilist_client.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/network/metered_network_service.dart';

/// A row's shows: null while loading, empty when there are none.
class RowShows {
  List<BangumiItem>? items;

  /// When AniList sent them.
  DateTime? at;
  bool failed = false;
}

/// Loads Discover's rows a few at a time as they are reached.
///
/// Shows kept from the last time come first and are replaced quietly once they
/// are old, so a row that was there never goes away again.
class DiscoverController extends ChangeNotifier {
  DiscoverController(this._store) {
    final picks = _store[_picksName];
    if (picks != null) _take(picks);
    for (final row in rows.take(_batch)) {
      final kept = _store[_nameOf(_kind, row)];
      if (kept != null) _restore(row, kept);
    }
    MeteredNetworkService.offline.addListener(_connectionChanged);
    _lifecycle = AppLifecycleListener(onResume: refreshIfOld);
  }

  static const _batch = 4;
  static const _perRow = 18;
  static const _featured = 6;
  static const _picksName = 'recommended';

  /// Fewer finished or started shows than this say little about taste.
  static const _enoughHistory = 3;
  static const _maxAge = Duration(hours: 2);
  static const _maxPicksAge = Duration(days: 1);

  /// What the page opens with, for [DiscoverStore.prepare].
  static List<String> get opening => [
        _picksName,
        for (final row
            in discoverRows(DiscoverKind.all, DateTime.now()).take(_batch))
          _nameOf(DiscoverKind.all, row),
      ];

  static String _nameOf(DiscoverKind kind, DiscoverRow row) =>
      '${kind.name}-${row.title.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-')}';

  final DiscoverStore _store;
  late final AppLifecycleListener _lifecycle;

  DiscoverKind _kind = DiscoverKind.all;
  DiscoverKind get kind => _kind;

  double scrollOffset = 0;

  final Map<DiscoverKind, List<DiscoverRow>> _rows = {};
  final Map<DiscoverRow, RowShows> _shows = {};
  final Set<DiscoverRow> _loading = {};

  /// The rows on the page at the moment.
  final Set<DiscoverRow> _inView = {};
  Timer? _again;
  bool _disposed = false;

  List<BangumiItem> _recommended = const [];
  List<int> _recommendedFor = const [];
  DateTime? _recommendedAt;
  bool _recommending = false;

  List<DiscoverRow> get rows =>
      _rows[_kind] ??= discoverRows(_kind, DateTime.now());

  RowShows showsOf(DiscoverRow row) => _shows[row] ??= RowShows();

  bool get failed => showsOf(rows.first).failed;

  void select(DiscoverKind kind) {
    _kind = _kind == kind ? DiscoverKind.all : kind;
    _changed();
    ensure(rows.first);
  }

  /// Whether the big card shows picks made from what was watched.
  bool get personal => _picks.length >= 3;

  Iterable<BangumiItem> get _picks => _kind == DiscoverKind.fresh
      ? const []
      : _recommended.where((item) =>
          _kind.formats.isEmpty ||
          _kind.formats.contains(item.images['format']));

  List<BangumiItem> get featured => personal
      ? _picks.take(_featured).toList()
      : (showsOf(rows.first).items ?? const []).take(_featured).toList();

  /// Picks shows from the most recently [watched] ones.
  Future<void> recommend(List<int> watched) async {
    final ids = watched.toSet().take(8).toList();
    if (_recommending ||
        ids.length < _enoughHistory ||
        listEquals(ids, _recommendedFor) &&
            !_isOld(_recommendedAt, _maxPicksAge)) {
      return;
    }
    _recommending = true;
    try {
      final seen = watched.toSet();
      final picks = KeptList(
        [
          for (final show in await AniListApi.recommendations(ids))
            if (show is Map && !seen.contains(show['id'])) show,
        ],
        DateTime.now(),
        madeFor: ids,
      );
      _take(picks);
      _changed();
      unawaited(_store.write(_picksName, picks));
    } catch (e) {
      KazumiLogger().w('Discover: no recommendations', error: e);
    } finally {
      _recommending = false;
    }
  }

  void _take(KeptList picks) {
    _recommended = AniListApi.parseMediaList(picks.shows);
    _recommendedFor = picks.madeFor;
    _recommendedAt = picks.at;
  }

  /// Loads [row] and the few after it.
  Future<void> ensure(DiscoverRow row) async {
    final rows = this.rows;
    final start = rows.indexOf(row);
    if (start < 0 || _done(row)) return;
    final wanted = [
      for (final next in rows.skip(start).take(_batch))
        if (!_done(next)) next,
    ];
    await _load(_kind, wanted);
  }

  bool _done(DiscoverRow row) =>
      _loading.contains(row) || !_isOld(showsOf(row).at, _maxAge);

  static bool _isOld(DateTime? at, Duration limit) =>
      at == null || DateTime.now().difference(at).abs() > limit;

  void _restore(DiscoverRow row, KeptList kept) => showsOf(row)
    ..items = AniListApi.parseMediaList(kept.shows)
    ..at = kept.at;

  Future<void> _load(DiscoverKind kind, List<DiscoverRow> wanted) async {
    _loading.addAll(wanted);
    try {
      await _loadKept(kind, wanted);
      final old = [
        for (final row in wanted)
          if (_isOld(showsOf(row).at, _maxAge)) row,
      ];
      if (old.isEmpty) return;
      final lists = await AniListApi.rawPages(
        [for (final row in old) row.query],
        perPage: _perRow,
      );
      final now = DateTime.now();
      for (final (i, row) in old.indexed) {
        final list = KeptList(lists[i], now);
        _restore(row, list);
        showsOf(row).failed = false;
        unawaited(_store.write(_nameOf(kind, row), list));
      }
    } catch (e) {
      KazumiLogger().w('Discover: rows failed', error: e);
      for (final row in wanted) {
        final shows = showsOf(row);
        shows.failed = shows.items == null;
      }
      _tryLater();
    } finally {
      _loading.removeAll(wanted);
      _changed();
    }
  }

  /// Shows what the phone kept of [wanted] while the new lists are on the way.
  Future<void> _loadKept(DiscoverKind kind, List<DiscoverRow> wanted) async {
    final empty = [
      for (final row in wanted)
        if (showsOf(row).items == null) row,
    ];
    if (empty.isEmpty) return;
    final kept = await Future.wait(
        [for (final row in empty) _store.read(_nameOf(kind, row))]);
    for (final (i, row) in empty.indexed) {
      if (kept[i] case final list?) _restore(row, list);
    }
    if (kept.any((list) => list != null)) _changed();
  }

  Future<void> retry(DiscoverRow row) {
    showsOf(row).failed = false;
    _changed();
    return ensure(row);
  }

  /// [row] came into view.
  void enter(DiscoverRow row) {
    _inView.add(row);
    ensure(row);
  }

  void leave(DiscoverRow row) => _inView.remove(row);

  /// Loads what is missing or old in the rows on the page. What they show,
  /// shows or an error, stays up until then.
  void refreshIfOld() {
    _again?.cancel();
    _again = null;
    for (final row in rows) {
      if (row == rows.first || _inView.contains(row)) ensure(row);
    }
  }

  void _tryLater() {
    if (_disposed) return;
    _again ??= Timer(AniListClient.instance.rest, refreshIfOld);
  }

  void _connectionChanged() {
    if (!MeteredNetworkService.offline.value) refreshIfOld();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _again?.cancel();
    _lifecycle.dispose();
    MeteredNetworkService.offline.removeListener(_connectionChanged);
    super.dispose();
  }
}
