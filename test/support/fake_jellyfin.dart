import 'dart:convert';
import 'dart:io';

/// Answers on this computer the way a Jellyfin server does, as far as the app
/// asks it.
class FakeJellyfin {
  FakeJellyfin._(this._server);

  static Future<FakeJellyfin> start() async {
    final fake =
        FakeJellyfin._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
    fake._server.listen(fake._answer);
    return fake;
  }

  final HttpServer _server;

  String get address => 'http://127.0.0.1:${_server.port}';

  /// What was asked for, without the address.
  final asked = <Uri>[];

  /// Of the last request.
  Map<String, String> headers = const {};

  /// What the library has, as Jellyfin describes it.
  List<Map<String, dynamic>> shows = [
    {'Id': 's1', 'Name': 'Frieren: Beyond Journey\'s End', 'ProductionYear': 2023, 'Type': 'Series'},
    {'Id': 'f1', 'Name': 'Your Name.', 'ProductionYear': 2016, 'Type': 'Movie'},
  ];
  Map<String, List<Map<String, dynamic>>> episodes = {
    's1': [
      {'Id': 'e0', 'Name': 'Recap', 'IndexNumber': 1, 'ParentIndexNumber': 0},
      for (var number = 1; number <= 3; number++)
        {
          'Id': 'e$number',
          'Name': 'Part $number',
          'IndexNumber': number,
          'ParentIndexNumber': 1,
          'PremiereDate': '2023-09-${28 + (number > 1 ? 1 : 0)}T00:00:00.0000000Z',
        },
    ],
  };

  /// The ids that aren't in the library any more.
  Set<String> missing = {};

  /// Changes when somebody signs out all devices.
  String token = 'secret-token';

  /// Answers instead of the library when it is set.
  void Function(HttpRequest request)? instead;

  Future<void> stop() => _server.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    asked.add(request.uri);
    headers = {
      for (final name in const ['authorization', 'accept', 'content-type'])
        name: ?request.headers.value(name),
    };
    if (instead case final instead?) return instead(request);

    void reply(Object? json, {int status = 200}) {
      request.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(json));
      request.response.close();
    }

    final path = request.uri.path;
    if (path == '/Users/AuthenticateByName') {
      final entered =
          jsonDecode(await utf8.decodeStream(request)) as Map<String, dynamic>;
      return entered['Username'] == 'kaito' && entered['Pw'] == 'pass word'
          ? reply({
              'User': {'Id': 'u1'},
              'AccessToken': token,
            })
          : reply(null, status: 401);
    }
    if (!(headers['authorization'] ?? '').contains('Token="$token"')) {
      return reply(null, status: 401);
    }
    final parts = request.uri.pathSegments;
    switch (parts) {
      case ['Items']:
        final wanted =
            request.uri.queryParameters['searchTerm']!.toLowerCase();
        return reply({
          'Items': [
            for (final show in shows)
              if ('${show['Name']}'.toLowerCase().contains(wanted)) show,
          ],
        });
      case ['Shows', final id, 'Episodes']:
        return reply({'Items': episodes[id] ?? const []});
      case ['Items', final id, 'PlaybackInfo'] when !missing.contains(id):
        return reply({
          'MediaSources': [
            {
              'Id': 'source of $id',
              'MediaStreams': [
                {'Type': 'Video', 'Index': 0},
                {'Type': 'Subtitle', 'Index': 1, 'IsExternal': false},
                {
                  'Type': 'Subtitle',
                  'Index': 2,
                  'IsExternal': true,
                  'IsTextSubtitleStream': true,
                  'Codec': 'ass',
                  'DisplayTitle': 'English - ASS - External',
                  'Language': 'eng',
                },
              ],
            },
          ],
        });
    }
    reply(null, status: 404);
  }
}
