import 'dart:convert';
import 'dart:io';

/// A Jellyfin server on this computer, as far as the example in the guide asks
/// it. Emby, which Jellyfin was made from, answers in the same way.
class FakeJellyfin {
  FakeJellyfin._(this._server);

  static Future<FakeJellyfin> start() async {
    final fake =
        FakeJellyfin._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
    fake._server.listen(fake._respond, onError: (_) {});
    return fake;
  }

  static const key = 'secret-key';

  final HttpServer _server;

  String get address => 'http://127.0.0.1:${_server.port}';

  /// What was asked for, without the address.
  final asked = <Uri>[];

  /// As Jellyfin describes them.
  List<Map<String, dynamic>> shows = [
    {'Id': 's1', 'Name': 'Frieren: Beyond Journey\'s End', 'ProductionYear': 2023, 'Type': 'Series'},
    {'Id': 'f1', 'Name': 'Your Name.', 'ProductionYear': 2016, 'Type': 'Movie'},
  ];
  Map<String, List<Map<String, dynamic>>> episodes = {
    's1': [
      {'Id': 'e0', 'Name': 'Recap', 'IndexNumber': 1, 'ParentIndexNumber': 0},
      for (var number = 1; number <= 3; number++)
        {'Id': 'e$number', 'Name': 'Part $number', 'IndexNumber': number, 'ParentIndexNumber': 1},
      // Both can list what there is no video of. Only Jellyfin can be asked to
      // leave it out.
      {'Id': 'e4', 'Name': 'Part 4', 'IndexNumber': 4, 'ParentIndexNumber': 1, 'LocationType': 'Virtual'},
    ],
  };

  Future<void> stop() => _server.close(force: true);

  Future<void> _respond(HttpRequest request) async {
    asked.add(request.uri);
    final (status, json) = _answer(
        request.uri, request.headers.value('authorization') ?? '');
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(json));
    await request.response.close();
  }

  (int, Object?) _answer(Uri address, String authorization) {
    if (authorization != 'MediaBrowser Token="$key"') return (401, null);
    // It doesn't mind how the names of the parameters are written.
    final query = {
      for (final MapEntry(:key, :value) in address.queryParameters.entries)
        key.toLowerCase(): value,
    };
    final all = [...shows, for (final some in episodes.values) ...some];
    switch (address.pathSegments) {
      case ['Items'] when query.containsKey('ids'):
        return (200, {
          'Items': [
            for (final item in all)
              if (item['Id'] == query['ids'])
                {...item, 'MediaSources': _sources('${item['Id']}')},
          ],
        });
      case ['Items']:
        final wanted = query['searchterm']!.toLowerCase();
        return (200, {
          'Items': [
            for (final show in shows)
              if ('${show['Name']}'.toLowerCase().contains(wanted)) show,
          ],
        });
      case ['Shows', final id, 'Episodes']:
        return (200, {'Items': episodes[id]});
      // Not what is in the video, only that it is there.
      case ['Videos', _, 'stream']:
        return (200, null);
    }
    return (404, null);
  }

  List<Map<String, dynamic>> _sources(String id) => [
        {
          'Id': 'source of $id',
          'Name': '1080p',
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
      ];
}
