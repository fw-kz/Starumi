import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:kazumi/services/modules/module_server.dart';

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

  /// Changes when somebody signs out all devices.
  String token = 'secret-token';

  /// The status and the answer. The user is "kaito" with "pass word".
  (int, Object?) answer(Uri address, {String authorization = '', Object? body}) {
    if (address.path == '/Users/AuthenticateByName') {
      return body is Map && body['Username'] == 'kaito' && body['Pw'] == 'pass word'
          ? (200, {'User': {'Id': 'u1'}, 'AccessToken': token})
          : (401, null);
    }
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
class LibraryServer extends ModuleServer {
  LibraryServer(this.library, {super.addresses});

  final JellyfinLibrary library;
  bool isOff = false;

  /// Holds the answers back for as long as it isn't complete.
  Completer<void>? holds;
  int asked = 0;

  /// Nobody gets an answer who hasn't decided about this.
  ModuleDoubt? doubt;

  @override
  ModuleTrust? trust;

  @override
  ModuleServer of(Map<String, String> account,
          {Duration? timeout, bool isSigningIn = false}) =>
      this..trust = ModuleTrust.of(account);

  @override
  Future<Object?> ask(
    Uri address, {
    String method = 'GET',
    Map<String, String> headers = const {},
    Object? body,
    Map<String, String>? form,
  }) async {
    asked++;
    await holds?.future;
    if (isOff) throw const ModuleFailure('The server is off');
    if (doubt case final doubt? when trust == null) throw doubt;
    final (status, json) = library.answer(address,
        authorization: headers['Authorization'] ?? '', body: body);
    return switch (status) {
      200 => json,
      401 => throw const ModuleFailure('Signed out', needsSignIn: true),
      _ => throw const ModuleFailure('Not there', isMissing: true),
    };
  }

  @override
  Future<({Uri address, Map<String, String> headers})> locate(
    Uri address, {
    Map<String, String> headers = const {},
  }) async {
    await ask(address, headers: headers);
    return (address: address, headers: headers);
  }
}

/// The same on this computer, for tests that go through the network.
class FakeJellyfin extends JellyfinLibrary {
  FakeJellyfin._(this._server, {required this.isSecure})
      : port = _server.port;

  /// With a [certificate] it only answers to https.
  static Future<FakeJellyfin> start(
      {SecurityContext? certificate, int port = 0}) async {
    final here = InternetAddress.loopbackIPv4;
    final fake = FakeJellyfin._(
      certificate == null
          ? await HttpServer.bind(here, port)
          : await HttpServer.bindSecure(here, port, certificate),
      isSecure: certificate != null,
    );
    fake._server.listen(fake._answer, onError: (_) {});
    return fake;
  }

  final HttpServer _server;
  final bool isSecure;

  final int port;
  String get address => '${isSecure ? 'https' : 'http'}://127.0.0.1:$port';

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
        'content-type',
        'range',
      ])
        name: ?request.headers.value(name),
    };
    if (instead case final instead?) return instead(request);
    await respond(request);
  }

  /// Answers with what is in the library.
  Future<void> respond(HttpRequest request) async {
    final sent = await utf8.decodeStream(request);
    final (status, json) = answer(
      request.uri,
      authorization: request.headers.value('authorization') ?? '',
      body: sent.isEmpty ? null : jsonDecode(sent),
    );
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(json));
    await request.response.close();
  }
}
