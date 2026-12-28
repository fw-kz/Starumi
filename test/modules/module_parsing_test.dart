// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/modules/module_error.dart';
import 'package:kazumi/services/modules/module_http_client.dart';
import 'package:kazumi/services/modules/module_models.dart';
import 'package:kazumi/services/modules/repo_loader.dart';

void main() {
  group('Module & Repository Parsing', () {
    test('parses formatVersion 2 with source defaults and timeoutSeconds', () {
      final loader = RepoLoader();
      final raw = jsonDecode('''
      {
        "formatVersion": 2,
        "id": "org.example.custom-json",
        "name": "Custom JSON Library",
        "version": "2.0.0",
        "author": "Library Owner",
        "source": {
          "defaultBaseUrl": "https://library.example.org",
          "allowCustomBaseUrl": true,
          "timeoutSeconds": 18
        },
        "auth": {
          "type": "token",
          "fields": [
            { "key": "baseUrl", "label": "Server address", "secret": false, "required": false },
            { "key": "token", "label": "Access token", "secret": true, "required": true }
          ],
          "inject": {
            "location": "header",
            "name": "Authorization",
            "prefix": "Bearer ",
            "fieldKey": "token"
          }
        },
        "requests": {
          "search": {
            "method": "GET",
            "path": "/search",
            "mapping": { "itemsPath": "items", "id": "id", "title": "title", "year": "year" }
          },
          "episodes": {
            "method": "GET",
            "path": "/shows/{{showId}}/episodes",
            "mapping": { "itemsPath": "episodes", "id": "id", "title": "title", "episode": "number" }
          },
          "stream": {
            "method": "GET",
            "path": "/episodes/{{episodeId}}/stream",
            "mapping": { "url": "url", "headersPath": "headers" }
          }
        }
      }
      ''') as Map<String, dynamic>;

      final module = loader.parseModuleJson(raw);
      expect(module.formatVersion, 2);
      expect(module.source.defaultBaseUrl, 'https://library.example.org');
      expect(module.source.timeout, const Duration(seconds: 18));
      expect(module.requests.stream.mapping['headersPath'], 'headers');
    });

    test('rejects unsupported formatVersion', () {
      final loader = RepoLoader();
      expect(
        () => loader.parseModuleJson({
          'formatVersion': 99,
          'id': 'future.mod',
          'name': 'Future Module',
          'requests': {
            'search': {'path': '/s'},
            'episodes': {'path': '/e'},
            'stream': {'path': '/v'},
          },
        }),
        throwsA(
          isA<ModuleException>()
              .having((e) => e.code, 'code', 'unsupported_format'),
        ),
      );
    });

    test('rejects module missing required fields', () {
      final loader = RepoLoader();
      expect(
        () => loader.parseModuleJson({'formatVersion': 2, 'name': 'Incomplete'}),
        throwsA(
          isA<ModuleException>()
              .having((e) => e.code, 'code', 'missing_fields'),
        ),
      );
    });

    test('parses repository manifest entries', () {
      final manifest = ModuleRepositoryManifest.fromJson({
        'name': 'Open & Home Repo',
        'author': 'Maintainer',
        'modules': [
          {
            'id': 'mod.one',
            'name': 'Module One',
            'version': '1.0.0',
            'author': 'A1',
            'url': 'https://example.org/one.json',
          },
          {
            'id': 'mod.two',
            'name': 'Module Two',
            'version': '2.0.0',
            'author': 'A2',
            'url': 'https://example.org/two.json',
          },
        ],
      });
      expect(manifest.modules.length, 2);
    });
  });

  group('HTTPS & Home-Network URL Validation', () {
    test('allows HTTPS and home/LAN HTTP URLs', () {
      for (final url in [
        'https://media.example.org/api',
        'http://localhost:8096',
        'http://127.0.0.1:8096',
        'http://nas.local:8096',
        'http://192.168.1.50:8096',
        'http://10.0.0.12:32400',
        'http://172.20.5.10:8096',
      ]) {
        expect(() => ModuleHttpClient.validateUrl(url), returnsNormally);
      }
    });

    test('blocks plain HTTP on public hosts and malformed URLs', () {
      expect(
        () =>
            ModuleHttpClient.validateUrl('http://remote-server.example.org/api'),
        throwsA(
          isA<ModuleException>()
              .having((e) => e.code, 'code', 'insecure_url'),
        ),
      );
      expect(
        () => ModuleHttpClient.validateUrl('not a url'),
        throwsA(
          isA<ModuleException>()
              .having((e) => e.code, 'code', 'invalid_url'),
        ),
      );
    });
  });
}
