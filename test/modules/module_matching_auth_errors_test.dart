// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/modules/module_credentials.dart';
import 'package:kazumi/services/modules/module_error.dart';
import 'package:kazumi/services/modules/module_http_client.dart';
import 'package:kazumi/services/modules/module_models.dart';
import 'package:kazumi/services/modules/module_repository.dart';
import 'package:kazumi/services/modules/module_service.dart';

class _InMemoryCredentialsStore extends ModuleCredentialsStore {
  final Map<String, String> _secrets = {};

  @override
  Future<void> writeSecret({
    required String moduleId,
    required String fieldKey,
    required String value,
  }) async {
    _secrets['$moduleId:$fieldKey'] = value;
  }

  @override
  Future<String?> readSecret({
    required String moduleId,
    required String fieldKey,
  }) async {
    return _secrets['$moduleId:$fieldKey'];
  }

  @override
  Future<void> deleteAllForModule(String moduleId) async {
    _secrets.removeWhere((k, _) => k.startsWith('$moduleId:'));
  }
}

class _StubHttpClient extends ModuleHttpClient {
  _StubHttpClient(this._handler);

  final Future<Map<String, dynamic>> Function(
    String url,
    Map<String, String> headers,
    Duration? timeout,
  ) _handler;

  @override
  Future<Map<String, dynamic>> getJsonObject(
    String rawUrl, {
    Map<String, String> headers = const {},
    Duration? timeout,
  }) {
    ModuleHttpClient.validateUrl(rawUrl);
    return _handler(rawUrl, headers, timeout);
  }
}

StarumiModule _sampleModule() => StarumiModule.fromJson({
      'formatVersion': 2,
      'id': 'test.source',
      'name': 'Test Library',
      'version': '1.0.0',
      'author': 'Tester',
      'source': {
        'defaultBaseUrl': 'https://default.example.org',
        'allowCustomBaseUrl': true,
        'timeoutSeconds': 9,
      },
      'auth': {
        'type': 'token',
        'fields': [
          {
            'key': 'baseUrl',
            'label': 'Server',
            'secret': false,
            'required': false,
          },
          {
            'key': 'token',
            'label': 'Token',
            'secret': true,
            'required': true,
          },
        ],
        'inject': {
          'location': 'header',
          'name': 'X-Token',
          'prefix': 'Bearer ',
          'fieldKey': 'token',
        },
      },
      'requests': {
        'search': {
          'method': 'GET',
          'path': '/search',
          'query': {'q': '{{query}}'},
          'mapping': {
            'itemsPath': 'results',
            'id': 'id',
            'title': 'title',
            'year': 'year',
          },
        },
        'episodes': {
          'method': 'GET',
          'path': '/shows/{{showId}}/episodes',
          'mapping': {
            'itemsPath': 'episodes',
            'id': 'id',
            'title': 'title',
            'season': 'season',
            'episode': 'episode',
          },
        },
        'stream': {
          'method': 'GET',
          'path': '/episodes/{{episodeId}}/play',
          'mapping': {
            'url': 'videoUrl',
            'headersPath': 'streamHeaders',
            'subtitlesPath': 'subs',
            'subtitleUrl': 'url',
            'subtitleLang': 'lang',
            'subtitleLabel': 'label',
          },
        },
      },
    });

void main() {
  test('ranks exact title and matching year first', () {
    final ranked = ModuleService.rankMatches(
      const [
        RemoteShowMatch(
          moduleId: 'm1',
          moduleName: 'Mod A',
          showId: '1',
          title: 'Frieren Side Story',
          year: 2023,
        ),
        RemoteShowMatch(
          moduleId: 'm1',
          moduleName: 'Mod A',
          showId: '2',
          title: "Frieren: Beyond Journey's End",
          year: 2023,
        ),
        RemoteShowMatch(
          moduleId: 'm1',
          moduleName: 'Mod A',
          showId: '3',
          title: "Frieren: Beyond Journey's End",
          year: 1999,
        ),
      ],
      targetTitle: "Frieren: Beyond Journey's End",
      targetYear: 2023,
    );
    expect(ranked.first.showId, '2');
  });

  test('injects Keychain secret, applies timeout, and merges headersPath',
      () async {
    final creds = _InMemoryCredentialsStore();
    final mod = _sampleModule();
    await creds.writeSecret(
      moduleId: mod.id,
      fieldKey: 'token',
      value: 'super-secret-token',
    );

    String? capturedAuthHeader;
    Duration? capturedTimeout;
    String? capturedUrl;

    final service = ModuleService(
      http: _StubHttpClient((url, headers, timeout) async {
        capturedUrl = url;
        capturedAuthHeader = headers['X-Token'];
        capturedTimeout = timeout;
        if (url.contains('/search')) {
          return {
            'results': [
              {'id': 'show-42', 'title': 'Anime Title', 'year': 2024},
            ],
          };
        }
        if (url.endsWith('/episodes')) {
          return {
            'episodes': [
              {'id': 'ep-2', 'title': 'Second', 'season': 1, 'episode': 2},
            ],
          };
        }
        return {
          'videoUrl': 'https://cdn.example.org/ep2.m3u8',
          'streamHeaders': {'Referer': 'https://cdn.example.org/'},
          'subs': [
            {
              'url': 'https://cdn.example.org/ep2-en.vtt',
              'lang': 'en',
              'label': 'English',
            },
          ],
        };
      }),
      credentials: creds,
    );

    final shows = await service.searchShows(
      module: mod,
      nonSecretValues: const {},
      query: 'Anime Title',
      year: 2024,
    );
    expect(capturedUrl, startsWith('https://default.example.org/search'));
    expect(capturedAuthHeader, 'Bearer super-secret-token');
    expect(capturedTimeout, const Duration(seconds: 9));

    final stream = await service.resolveStream(
      module: mod,
      nonSecretValues: const {},
      showId: shows.first.showId,
      episodeId: 'ep-2',
    );
    expect(stream.streamUrl, 'https://cdn.example.org/ep2.m3u8');
    expect(stream.headers['Referer'], 'https://cdn.example.org/');
    expect(stream.subtitles.length, 1);
  });

  test('persists state without leaking secrets to disk', () async {
    final tempDir = await Directory.systemTemp.createTemp('starumi_mod_test_');
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    final creds = _InMemoryCredentialsStore();
    final store = ModuleStateStore(storageDir: tempDir, credentials: creds);
    final mod = _sampleModule();
    await store.addOrUpdateModule(mod);
    await store.saveAuthValues(
      module: mod,
      values: {
        'baseUrl': 'https://home.example.org',
        'token': 'secret-val',
      },
    );
    await store.saveShowBinding(
      const SavedShowBinding(
        showKey: 'anilist:101',
        moduleId: 'test.source',
        remoteShowId: 'remote-99',
      ),
    );

    final rawDisk =
        await File('${tempDir.path}/starumi_modules_v1.json').readAsString();
    expect(jsonDecode(rawDisk).toString().contains('secret-val'), isFalse);
  });

  test('handles missing auth, timeout, and 401 errors', () async {
    final creds = _InMemoryCredentialsStore();
    final mod = _sampleModule();
    final slowService = ModuleService(
      http: _StubHttpClient((_, _, _) async => throw TimeoutException('slow')),
      credentials: creds,
    );

    await expectLater(
      () => slowService.searchShows(
        module: mod,
        nonSecretValues: const {},
        query: 'test',
      ),
      throwsA(
        isA<ModuleException>().having((e) => e.code, 'code', 'auth_required'),
      ),
    );

    await creds.writeSecret(
      moduleId: mod.id,
      fieldKey: 'token',
      value: 'tok',
    );
    await expectLater(
      () => slowService.searchShows(
        module: mod,
        nonSecretValues: const {},
        query: 'test',
      ),
      throwsA(
        isA<ModuleException>().having((e) => e.code, 'code', 'timeout'),
      ),
    );

    final unauthService = ModuleService(
      http: _StubHttpClient(
        (_, _, _) async => throw ModuleErrors.httpStatus(401),
      ),
      credentials: creds,
    );
    await expectLater(
      () => unauthService.searchShows(
        module: mod,
        nonSecretValues: const {},
        query: 'test',
      ),
      throwsA(
        isA<ModuleException>().having((e) => e.code, 'code', 'auth_rejected'),
      ),
    );
  });
}
