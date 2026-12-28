import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:kazumi/request/core/dio_factory.dart';

/// One episode as listed on a show's page.
class EpisodeInfo {
  const EpisodeInfo({
    required this.number,
    this.title,
    this.airDate,
    this.place,
    this.overall,
    this.picture,
    this.overview,
    this.length,
  });

  final int number;

  /// English name, null when nobody has written one down.
  final String? title;
  final DateTime? airDate;

  /// Where TheTVDB puts it, which is how most video libraries are sorted. A
  /// show of AniList can be the second half of a season there.
  final ({int season, int number})? place;

  /// Its number when all seasons are counted as one.
  final int? overall;

  /// The address of a scene from it.
  final String? picture;

  /// What it is about.
  final String? overview;
  final Duration? length;

  String get label => title ?? 'Episode $number';
}

/// What ani.zip knows about an AniList show: other sites' IDs and episodes.
abstract final class ShowDetailsService {
  static final Map<int, Future<Map<String, dynamic>>> _lookups = {};

  /// Empty when the show isn't listed there.
  static Future<Map<String, dynamic>> lookup(int id) =>
      _lookups[id] ??= _fetch(id).catchError((Object error) {
        // Not kept, so the next visit tries again.
        _lookups.remove(id);
        throw error;
      });

  static Future<Map<String, dynamic>> _fetch(int id) async {
    try {
      final response = await DioFactory.apiDio.get<Map<String, dynamic>>(
        'https://api.ani.zip/mappings',
        queryParameters: {'anilist_id': id},
        options: Options(
          responseType: ResponseType.json,
          receiveTimeout: const Duration(seconds: 8),
        ),
      );
      return response.data ?? const {};
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return const {};
      rethrow;
    }
  }

  static Future<List<EpisodeInfo>> episodes(int id, {int? total}) async {
    Map<String, dynamic> data;
    try {
      data = await lookup(id);
    } catch (_) {
      data = const {};
    }
    return parseEpisodes(data, total: total, now: DateTime.now());
  }

  /// What the episodes are called, by number. Those without a name are left
  /// out.
  static Future<Map<int, String>> names(int id) async => {
        for (final episode in await episodes(id))
          episode.number: ?episode.title,
      };

  /// Names come from ani.zip and [total], AniList's count, fills any gaps.
  /// Episodes that haven't aired yet are left out.
  @visibleForTesting
  static List<EpisodeInfo> parseEpisodes(
    Map<String, dynamic> data, {
    int? total,
    required DateTime now,
  }) {
    final found = <int, EpisodeInfo>{};
    final raw = data['episodes'];
    if (raw is Map) {
      for (final MapEntry(:key, :value) in raw.entries) {
        // Specials are filed as "S1", "S2" and so on.
        final number = int.tryParse('$key');
        if (number == null || number < 1 || value is! Map) continue;
        final titles = value['title'];
        // Some names have a backtick where an apostrophe belongs.
        final title = titles is Map
            ? '${titles['en'] ?? ''}'.trim().replaceAll('`', '’')
            : '';
        final placeholder =
            RegExp(r'^(episode\s*\d+|tba|tbd)?$', caseSensitive: false);
        found[number] = EpisodeInfo(
          number: number,
          title: placeholder.hasMatch(title) ? null : title,
          airDate: DateTime.tryParse(
              '${value['airDateUtc'] ?? value['airDate'] ?? ''}'),
          place: switch ((value['seasonNumber'], value['episodeNumber'])) {
            (final int season, final int number) =>
              (season: season, number: number),
            _ => null,
          },
          overall: switch (value['absoluteEpisodeNumber']) {
            final int number => number,
            _ => null,
          },
          picture: switch (value['image']) {
            final String address when address.startsWith('https://') =>
              address,
            _ => null,
          },
          overview: switch ('${value['overview'] ?? value['summary'] ?? ''}'
              .replaceAll(RegExp(r'\s+'), ' ')
              .replaceAll('`', '’')
              .trim()) {
            '' => null,
            final text => text,
          },
          length: switch (value['runtime'] ?? value['length']) {
            final num minutes when minutes > 0 =>
              Duration(minutes: minutes.round()),
            _ => null,
          },
        );
      }
    }
    final last = [
      total ?? 0,
      if (total == null) ...found.keys,
    ].fold(0, (a, b) => a > b ? a : b);
    // The first episode still to come ends the list.
    final coming = [
      for (final episode in found.values)
        if (episode.airDate?.isAfter(now) ?? false) episode.number,
    ].fold(last + 1, (a, b) => a < b ? a : b);
    return [
      for (var number = 1; number <= last && number < coming; number++)
        found[number] ?? EpisodeInfo(number: number),
    ];
  }
}
