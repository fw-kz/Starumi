import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:kazumi/request/config/api_endpoints.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/services/platform/app_window.dart';
import 'package:kazumi/utils/version.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// A newer version of the app for Windows, as its release on GitHub has it.
class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.notes,
    required this.url,
    required this.size,
    required this.sha256,
  });

  final String version;

  /// What is new, without the marks of Markdown.
  final String notes;
  final String url;
  final int size;

  /// What GitHub worked out from the file when it was put there.
  final String sha256;

  static const _file = 'Starumi-Setup.exe';
  static const _place = '${ApiEndpoints.sourceUrl}/releases/download/';

  /// The newest of [releases] that is newer than [current], or null. A release
  /// that is only for the iPhone has no installer, and doesn't count.
  static AppUpdate? newest(List<dynamic> releases, {required String current}) {
    AppUpdate? best;
    for (final release in releases.whereType<Map<dynamic, dynamic>>()) {
      if (release['draft'] == true || release['prerelease'] == true) continue;
      final version = RegExp(r'^v?(\d+(?:\.\d+)*)$')
          .firstMatch('${release['tag_name']}')
          ?.group(1);
      if (version == null || !needUpdate(best?.version ?? current, version)) {
        continue;
      }
      final assets = release['assets'];
      if (assets is! List) continue;
      for (final asset in assets.whereType<Map<dynamic, dynamic>>()) {
        if (asset['name'] != _file) continue;
        final url = '${asset['browser_download_url']}';
        final digest = RegExp(r'^sha256:([0-9a-f]{64})$')
            .firstMatch('${asset['digest']}'.toLowerCase())
            ?.group(1);
        final size = asset['size'];
        // Nothing gets installed that can't be checked.
        if (!url.startsWith(_place) || digest == null || size is! int) continue;
        best = AppUpdate(
          version: version,
          notes: plainNotes('${release['body'] ?? ''}'),
          url: url,
          size: size,
          sha256: digest,
        );
      }
    }
    return best;
  }

  @visibleForTesting
  static String plainNotes(String markdown) => markdown
      .replaceAll('\r', '')
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll(RegExp(r'!\[[^\]]*\]\([^)]*\)'), '')
      .replaceAllMapped(
          RegExp(r'\[([^\]]*)\]\([^)]*\)'), (match) => match[1]!)
      .replaceAll(RegExp(r'^#+\s*', multiLine: true), '')
      .replaceAll(RegExp(r'^\s*[-*]\s+', multiLine: true), '• ')
      .replaceAll(RegExp(r'\*\*|__|`'), '')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

/// The file isn't the one that GitHub has.
class DamagedUpdate implements Exception {
  const DamagedUpdate();
}

abstract final class AppUpdater {
  static const _releases =
      'https://api.github.com/repos/fw-kz/Starumi/releases';

  /// The installer has put the app here. The one from the zip file can lie
  /// anywhere, and people replace that by hand.
  static bool get isInstalled =>
      Platform.isWindows &&
      File(path.join(File(Platform.resolvedExecutable).parent.path,
              'unins000.exe'))
          .existsSync();

  static Future<AppUpdate?> find() async {
    final response = await DioFactory.apiDio.get<List<dynamic>>(
      _releases,
      queryParameters: {'per_page': 15},
      options: Options(headers: {
        'accept': 'application/vnd.github+json',
        'user-agent': 'Starumi/${ApiEndpoints.version}',
      }),
    );
    return AppUpdate.newest(response.data ?? const [],
        current: ApiEndpoints.version);
  }

  /// Fetches the installer and checks that it is the one on GitHub.
  static Future<File> download(
    AppUpdate update, {
    required ValueChanged<double> onProgress,
    CancelToken? cancel,
  }) async {
    final folder = Directory(
        path.join((await getTemporaryDirectory()).path, 'Starumi update'));
    // One that is left from before.
    if (await folder.exists()) await folder.delete(recursive: true);
    await folder.create(recursive: true);
    final file =
        File(path.join(folder.path, 'Starumi-Setup-${update.version}.exe'));
    await DioFactory.downloadDio.download(
      update.url,
      file.path,
      cancelToken: cancel,
      onReceiveProgress: (received, _) =>
          onProgress((received / update.size).clamp(0, 1)),
    );
    if (!await isGenuine(file, update)) {
      await folder.delete(recursive: true);
      throw const DamagedUpdate();
    }
    return file;
  }

  @visibleForTesting
  static Future<bool> isGenuine(File file, AppUpdate update) async =>
      await file.length() == update.size &&
      '${await sha256.bind(file.openRead()).first}' == update.sha256;

  /// Ends the app. The installer opens the new one when it is done.
  static Future<void> install(File file) async {
    await Process.start(
      file.path,
      const ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/OPENAFTER=1'],
      mode: ProcessStartMode.detached,
    );
    await AppWindow.instance.quit();
  }
}
