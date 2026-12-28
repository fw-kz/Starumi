import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:kazumi/services/modules/module_error.dart';
import 'package:kazumi/services/modules/module_http_client.dart';
import 'package:kazumi/services/modules/module_trust.dart';

/// What a Jellyfin server has and how it answers, as far as the app asks it.
/// Emby, which Jellyfin was made from, answers in the same way.
class JellyfinLibrary {
  /// As Jellyfin describes them.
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
      // Both can list what there is no video of. Only Jellyfin can be asked to
      // leave it out.
      {
        'Id': 'e4',
        'Name': 'Part 4',
        'IndexNumber': 4,
        'ParentIndexNumber': 1,
        'LocationType': 'Virtual',
      },
    ],
  };

  /// The ids that aren't in the library any more.
  Set<String> missing = {};

  /// The key that somebody has made in its dashboard.
  String token = 'secret-token';

  /// The status and the answer.
  (int, Object?) answer(Uri address, {String authorization = ''}) {
    // Quotation marks around it are usual, but both do without.
    if (!RegExp('Token="?${RegExp.escape(token)}"?(,|\$)')
        .hasMatch(authorization)) {
      return (401, null);
    }
    // Neither of them minds how the names of the parameters are written.
    final query = {
      for (final MapEntry(:key, :value) in address.queryParameters.entries)
        key.toLowerCase(): value,
    };
    switch (address.pathSegments) {
      case ['Items']:
        final wanted = (query['searchterm'] ?? '').toLowerCase();
        return (200, {
          'Items': [
            for (final show in shows)
              if ('${show['Name']}'.toLowerCase().contains(wanted)) show,
          ],
        });
      case ['Shows', final id, 'Episodes']:
        return (200, {
          'Items': [
            for (final episode in episodes[id] ?? const <Map>[])
              if (query['ismissing'] != 'false' ||
                  episode['LocationType'] != 'Virtual')
                episode,
          ],
        });
      case ['Items', final id, 'PlaybackInfo'] when !missing.contains(id):
        return (200, {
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
      // Not what is in the video, only that it is there.
      case ['Videos', final id, 'stream'] when !missing.contains(id):
        return (200, null);
    }
    return (404, null);
  }
}

/// Asks a [library] without a network, for tests in which time stands still.
class LibraryServer extends ModuleHttpClient {
  LibraryServer(this.library);

  final JellyfinLibrary library;

  /// What there is at example.com, by its address.
  final files = <String, Object>{};
  bool isOff = false;

  /// Holds the answers back for as long as it isn't complete.
  Completer<void>? holds;
  int asked = 0;

  /// Nobody gets an answer who hasn't decided about this.
  ModuleDoubt? doubt;
  ModuleTrust? _trust;

  @override
  ModuleHttpClient trusting(ModuleTrust? trust) => this.._trust = trust;

  @override
  ModuleHttpClient signingIn() => this;

  @override
  Future<Map<String, dynamic>> getJsonObject(
    String rawUrl, {
    Map<String, String> headers = const {},
    Duration? timeout,
  }) async {
    ModuleHttpClient.validateUrl(rawUrl, trust: _trust);
    asked++;
    await holds?.future;
    if (isOff) throw ModuleErrors.timedOut;
    final address = Uri.parse(rawUrl);
    if (address.host == 'example.com') {
      final file = files[rawUrl];
      if (file == null) throw ModuleErrors.httpStatus(404);
      return ModuleHttpClient.parseJsonObject(utf8.encode(jsonEncode(file)));
    }
    if (doubt case final doubt? when _trust == null) throw doubt;
    final (status, json) = library.answer(address,
        authorization: headers['Authorization'] ?? '');
    if (status != 200) throw ModuleErrors.httpStatus(status);
    return json as Map<String, dynamic>? ?? const {};
  }

  @override
  Future<({String url, Map<String, String> headers})> locate(
    String rawUrl, {
    Map<String, String> signIn = const {},
    Map<String, String> headers = const {},
    Duration? timeout,
  }) async {
    await getJsonObject(rawUrl, headers: signIn);
    return (url: rawUrl, headers: {...headers, ...signIn});
  }
}

/// The same on this computer, for tests that go through the network.
class FakeJellyfin extends JellyfinLibrary {
  FakeJellyfin._(this._server, {required this.isSecure})
      : host = _server.address.address,
        port = _server.port;

  /// With a [certificate] it only answers to https. This computer has many
  /// addresses, and all but the usual [host] pass for one in the internet.
  static Future<FakeJellyfin> start({
    SecurityContext? certificate,
    String host = '127.0.0.1',
    int port = 0,
  }) async {
    final fake = FakeJellyfin._(
      certificate == null
          ? await HttpServer.bind(host, port)
          : await HttpServer.bindSecure(host, port, certificate),
      isSecure: certificate != null,
    );
    fake._server.listen(fake._answer, onError: (_) {});
    return fake;
  }

  final HttpServer _server;
  final bool isSecure;

  final String host;
  final int port;
  String get address => '${isSecure ? 'https' : 'http'}://$host:$port';

  /// What was asked for, without the address.
  final asked = <Uri>[];

  /// Of the last request.
  Map<String, String> headers = const {};

  /// Answers instead of the library when it is set.
  void Function(HttpRequest request)? instead;

  Future<void> stop() => _server.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    asked.add(request.uri);
    headers = {
      for (final name in const [
        'authorization',
        'accept',
        'range',
      ])
        name: ?request.headers.value(name),
    };
    if (instead case final instead?) return instead(request);
    await respond(request);
  }

  /// Answers with what is in the library.
  Future<void> respond(HttpRequest request) async {
    final (status, json) = answer(
      request.uri,
      authorization: request.headers.value('authorization') ?? '',
    );
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(json));
    await request.response.close();
  }
}
