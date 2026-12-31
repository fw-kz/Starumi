import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/app_updater.dart';

void main() {
  const place = 'https://github.com/fw-kz/Starumi/releases/download';
  final digest = 'sha256:${'ab' * 32}';

  Map<String, dynamic> release(
    String version, {
    String? url,
    String? check,
    String file = 'Starumi-Setup.exe',
    bool draft = false,
    bool prerelease = false,
  }) =>
      {
        'tag_name': version,
        'draft': draft,
        'prerelease': prerelease,
        'body': '## New\n- **One** [thing](https://a.b)',
        'assets': [
          {
            'name': file,
            'size': 3,
            'digest': check ?? digest,
            'browser_download_url': url ?? '$place/$version/$file',
          },
        ],
      };

  String? found(List<dynamic> releases, [String current = '1.5.1']) =>
      AppUpdate.newest(releases, current: current)?.version;

  test('finds the newest version, in whatever order they come', () {
    expect(found([release('1.5.2'), release('1.10.0'), release('1.6.0')]),
        '1.10.0');
    expect(found([release('v1.5.2')]), '1.5.2');
  });

  test('has nothing to offer when the app is up to date', () {
    expect(found([release('1.5.1'), release('1.5.0')]), isNull);
    expect(found(const []), isNull);
  });

  test('leaves out what isn\'t for Windows or isn\'t finished', () {
    expect(
      found([
        release('1.6.0', file: 'Starumi-1.6.0.ipa'),
        release('1.7.0', draft: true),
        release('1.8.0', prerelease: true),
        release('latest'),
        {'tag_name': '1.9.0'},
        release('1.5.2'),
      ]),
      '1.5.2',
    );
  });

  test('leaves out what can\'t be checked or lies elsewhere', () {
    expect(found([release('1.6.0', check: '')]), isNull);
    expect(found([release('1.6.0', check: 'md5:1234')]), isNull);
    expect(
        found([release('1.6.0', url: 'https://example.com/Starumi-Setup.exe')]),
        isNull);
  });

  test('shows the notes without marks', () {
    expect(AppUpdate.newest([release('1.6.0')], current: '1.5.1')!.notes,
        'New\n• One thing');
  });

  test('only takes the very file that GitHub has', () async {
    final folder = await Directory.systemTemp.createTemp('update');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/a')..writeAsStringSync('abc');
    AppUpdate update(int size, String sha256) => AppUpdate(
        version: '2', notes: '', url: '', size: size, sha256: sha256);
    const abc =
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';
    expect(await AppUpdater.isGenuine(file, update(3, abc)), isTrue);
    expect(await AppUpdater.isGenuine(file, update(4, abc)), isFalse);
    expect(await AppUpdater.isGenuine(file, update(3, 'ab' * 32)), isFalse);
  });
}
