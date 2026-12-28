import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/show_details_service.dart';

/// A part of an episode that people may have seen often enough.
enum SkipKind {
  opening('Skip opening', 'Opening skipped'),
  ending('Skip ending', 'Ending skipped'),
  recap('Skip recap', 'Recap skipped');

  const SkipKind(this.action, this.done);

  final String action;
  final String done;
}

class SkipPart {
  const SkipPart(this.kind, this.start, this.end);

  final SkipKind kind;
  final Duration start;
  final Duration end;

  /// The last seconds aren't worth a button.
  bool holds(Duration position) =>
      position >= start && position < end - const Duration(seconds: 3);

  @override
  bool operator ==(Object other) =>
      other is SkipPart &&
      other.kind == kind &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(kind, start, end);

  @override
  String toString() => '${kind.name} $start–$end';
}

/// Finds out where the opening and the ending of an episode are.
abstract final class SkipTimes {
  static final _names = {
    SkipKind.opening: RegExp(
        r'^(nc)?(op|opening|intro|introduction)\b(?!\s*to\b)|オープニング',
        caseSensitive: false),
    SkipKind.ending: RegExp(
        r'^(nc)?(ed|ending|outro|(end(ing)?\s+)?credits)\b|エンディング',
        caseSensitive: false),
    SkipKind.recap:
        RegExp(r'^(recap|previously)\b|あらすじ', caseSensitive: false),
  };

  /// What the chapters of a video say. Many files have some, and they know it
  /// best.
  static List<SkipPart> fromChapters(
      List<({String title, Duration start})> chapters, Duration length) {
    final parts = <SkipPart>[];
    for (final (i, chapter) in chapters.indexed) {
      final kind = _names.entries
          .where((name) => name.value.hasMatch(chapter.title.trim()))
          .firstOrNull
          ?.key;
      if (kind == null) continue;
      final end =
          i + 1 < chapters.length ? chapters[i + 1].start : length;
      final part = SkipPart(kind, chapter.start, end);
      if (_isLikely(part, length)) parts.add(part);
    }
    return parts;
  }

  /// A chapter that is called "Intro" can also be everything until the first
  /// break.
  static bool _isLikely(SkipPart part, Duration length) {
    final takes = part.end - part.start;
    return part.start >= Duration.zero &&
        part.end <= length + const Duration(seconds: 2) &&
        takes >= const Duration(seconds: 10) &&
        takes <= const Duration(minutes: 4);
  }

  /// What people have written down on AniSkip about an [episode] of the show
  /// with this [id] on AniList. Empty when nobody has, or it can't be asked.
  static Future<List<SkipPart>> lookUp(
      int id, int episode, Duration length) async {
    if (length <= Duration.zero) return const [];
    try {
      final mappings = (await ShowDetailsService.lookup(id))['mappings'];
      final show = mappings is Map ? mappings['mal_id'] : null;
      if (show is! int) return const [];
      final response = await DioFactory.apiDio.get<Map<String, dynamic>>(
        'https://api.aniskip.com/v2/skip-times/$show/$episode',
        queryParameters: {
          'types': ['op', 'ed', 'mixed-op', 'mixed-ed', 'recap'],
          'episodeLength': (length.inMilliseconds / 1000).toStringAsFixed(3),
        },
        options: Options(
          responseType: ResponseType.json,
          listFormat: ListFormat.multiCompatible,
          receiveTimeout: const Duration(seconds: 10),
        ),
      );
      return read(response.data, length);
    } on DioException catch (e) {
      // It answers so when it has nothing.
      if (e.response?.statusCode != 404) {
        KazumiLogger().w('SkipTimes: lookup failed', error: e);
      }
      return const [];
    } catch (e) {
      KazumiLogger().w('SkipTimes: lookup failed', error: e);
      return const [];
    }
  }

  @visibleForTesting
  static List<SkipPart> read(Object? json, Duration length) {
    final found = <SkipKind, SkipPart>{};
    if (json case {'results': final List results}) {
      for (final result in results) {
        if (result
            case {
              'interval': {
                'startTime': final num start,
                'endTime': final num end,
              },
              'skipType': final String type,
            }) {
          final kind = switch (type) {
            'op' || 'mixed-op' => SkipKind.opening,
            'ed' || 'mixed-ed' => SkipKind.ending,
            'recap' => SkipKind.recap,
            _ => null,
          };
          if (kind == null) continue;
          Duration at(num seconds) =>
              Duration(milliseconds: (seconds * 1000).round());
          final part = SkipPart(kind, at(start), at(end));
          // The first is the one that most people agree on.
          if (_isLikely(part, length)) found.putIfAbsent(kind, () => part);
        }
      }
    }
    return found.values.toList();
  }
}
