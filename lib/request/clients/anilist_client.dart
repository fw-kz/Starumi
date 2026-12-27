import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/request/core/network_error_mapper.dart';
import 'package:kazumi/request/core/network_exception.dart';
import 'package:kazumi/services/network/metered_network_service.dart';

/// Asks AniList, and asks again when no answer came.
///
/// A phone loses single requests all the time: its connection isn't up yet
/// when the app opens, or it died while the app was in the background. One of
/// those must never look like having no internet.
class AniListClient {
  AniListClient({Dio Function()? dio, this.pauses = _pauses})
      : _dio = dio ?? (() => DioFactory.apiDio);

  /// The one the app uses. Tests put another in its place.
  static AniListClient instance = AniListClient();

  static const endpoint = 'https://graphql.anilist.co';

  static const _pauses = [
    Duration(milliseconds: 400),
    Duration(milliseconds: 1200),
    Duration(seconds: 3),
  ];

  /// How long to leave AniList alone after one failure, after two and so on.
  static const _rests = [
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 40),
    Duration(minutes: 2),
  ];

  /// Nobody looks at an empty page for longer than this.
  static const _patience = Duration(seconds: 15);

  static const _keepAnswers = Duration(minutes: 10);
  static const _maxAnswers = 40;

  final Dio Function() _dio;

  /// The waits before the second, third and later goes at a request.
  final List<Duration> pauses;

  final _answers = <String, (DateTime, Future<Map<String, dynamic>>)>{};
  DateTime? _busyUntil;
  DateTime? _failedAt;
  int _failures = 0;

  /// AniList allows a number of requests each minute, and answers none until
  /// the minute is over when there were more.
  bool get isBusy => _busyUntil?.isAfter(DateTime.now()) ?? false;

  /// How long whoever got no answer should wait before asking by itself.
  Duration get rest {
    final busyUntil = _busyUntil;
    if (busyUntil != null && isBusy) {
      return busyUntil.difference(DateTime.now()) + const Duration(seconds: 1);
    }
    return _rests[(_failures - 1).clamp(0, _rests.length - 1)];
  }

  /// The `data` of AniList's answer. Going back to a page doesn't ask for the
  /// same again.
  Future<Map<String, dynamic>> query(
    String text, [
    Map<String, dynamic> variables = const {},
  ]) {
    final now = DateTime.now();
    _answers.removeWhere(
        (_, answer) => now.difference(answer.$1) > _keepAnswers);
    final key = jsonEncode([text, variables]);
    if (_answers[key] case (_, final known)?) return known;
    final answer = _ask(text, variables);
    _answers[key] = (now, answer);
    while (_answers.length > _maxAnswers) {
      _answers.remove(_answers.keys.first);
    }
    // Only an answer is worth keeping. Whoever asked still gets the error.
    unawaited(answer.then((_) {}, onError: (_) {
      if (_answers[key]?.$2 == answer) _answers.remove(key);
    }));
    return answer;
  }

  Future<Map<String, dynamic>> _ask(
    String text,
    Map<String, dynamic> variables,
  ) async {
    final started = DateTime.now();
    for (var go = 0; ; go++) {
      if (isBusy) {
        throw const NetworkException(
          type: NetworkExceptionType.badResponse,
          message: 'AniList is busy. Try again in a moment',
          statusCode: 429,
        );
      }
      try {
        final answer = await _send(text, variables);
        _failures = 0;
        return answer;
      } on DioException catch (e) {
        if (e.response?.statusCode == 429) {
          _busyUntil = freeAgain(e.response!.headers, DateTime.now());
          continue;
        }
        final waited = DateTime.now().difference(started);
        if (!_passes(e) ||
            go == pauses.length ||
            waited > _patience ||
            // Without any connection only the phone can change that.
            go > 0 && MeteredNetworkService.offline.value) {
          _countFailure(started);
          throw await NetworkErrorMapper.mapException(e);
        }
      }
      await Future<void>.delayed(pauses[go]);
    }
  }

  Future<Map<String, dynamic>> _send(
    String text,
    Map<String, dynamic> variables,
  ) async {
    final response = await _dio().post<Map<String, dynamic>>(
      endpoint,
      data: {'query': text, 'variables': variables},
      options: Options(
        contentType: Headers.jsonContentType,
        responseType: ResponseType.json,
        connectTimeout: const Duration(seconds: 7),
        headers: {'accept': 'application/json'},
      ),
    );
    final data = response.data?['data'];
    if (data is! Map) throw const FormatException('Empty AniList response');
    return Map<String, dynamic>.from(data);
  }

  /// Whether the same request may well get an answer a moment later.
  static bool _passes(DioException error) => switch (error.type) {
        DioExceptionType.connectionError ||
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.unknown =>
          true,
        DioExceptionType.badResponse =>
          (error.response?.statusCode ?? 0) >= 500,
        _ => false,
      };

  /// Requests that failed side by side count as one failure.
  void _countFailure(DateTime started) {
    if (_failedAt?.isAfter(started) ?? false) return;
    _failedAt = DateTime.now();
    _failures++;
  }

  /// When AniList takes requests again, from the headers it sends with a 429.
  static DateTime freeAgain(Headers headers, DateTime now) {
    final wait = int.tryParse(headers.value('retry-after') ?? '');
    final reset = int.tryParse(headers.value('x-ratelimit-reset') ?? '');
    final seconds = wait ??
        (reset == null
            ? 60
            : reset - now.millisecondsSinceEpoch ~/ Duration.millisecondsPerSecond);
    // The phone's clock may be wrong, and the limit is one of a minute.
    return now.add(Duration(seconds: math.min(math.max(seconds, 1), 90)));
  }
}
