import 'dart:io';

import 'package:collection/collection.dart' show compareNatural;
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/utils/episode_number.dart';
import 'package:kazumi/utils/platform.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// A video to add, with the subtitle files that go with it.
class ChosenVideo {
  const ChosenVideo(this.file, {this.name, this.subtitles = const []});

  final File file;

  /// What the file was called. Null when that says nothing, as in Photos.
  final String? name;
  final List<File> subtitles;
}

/// A file was chosen for its subtitles and has none.
class NotSubtitlesException implements Exception {
  const NotSubtitlesException();
}

/// Where videos come from, and which files are some.
abstract final class VideoFiles {
  /// What the player has a reader for.
  static const _videos = {
    '.mkv', '.mp4', '.m4v', '.mov', '.webm', '.avi', '.ts', '.m2ts', '.mts', //
    '.flv', '.wmv', '.mpg', '.mpeg', '.ogv', '.ogm', '.3gp',
  };
  static const _subtitles = {'.srt', '.ass', '.ssa', '.vtt'};

  static bool isVideo(String name) =>
      _videos.contains(path.extension(name).toLowerCase());

  static bool isSubtitles(String name) =>
      _subtitles.contains(path.extension(name).toLowerCase());

  /// The videos among [files] in the order of their names, each with its
  /// subtitles: those that share its name, or else speak of the same episode.
  static List<ChosenVideo> pair(Iterable<File> files) {
    String nameOf(File file) => path.basename(file.path);
    String stem(File file) =>
        path.basenameWithoutExtension(file.path).toLowerCase();

    final videos = files.where((file) => isVideo(file.path)).toList()
      ..sort((a, b) => compareNatural(stem(a), stem(b)));
    final subtitles = {for (final video in videos) video: <File>[]};
    for (final file in files.where((file) => isSubtitles(file.path))) {
      // Subtitles often have their language between the name and the ending.
      final sameName = videos.where((video) =>
          stem(file) == stem(video) || stem(file).startsWith('${stem(video)}.'));
      final episode = episodeNumberIn(nameOf(file));
      final sameEpisode = videos.where((video) =>
          episode != null && episodeNumberIn(nameOf(video)) == episode);
      final video = sameName.firstOrNull ??
          (videos.length == 1 ? videos.single : sameEpisode.firstOrNull);
      subtitles[video]?.add(file);
    }
    return [
      for (final video in videos)
        ChosenVideo(video,
            name: nameOf(video), subtitles: subtitles[video]!),
    ];
  }

  /// Copies of what is chosen in Apple's Files, or the files themselves on a
  /// computer. Empty when nothing is.
  static Future<List<File>> fromFiles() async {
    // The phone doesn't know every kind of video by its ending, so asking for
    // videos would leave some of them out.
    final chosen = await FilePicker.platform
        .pickFiles(type: FileType.any, allowMultiple: true);
    return [
      for (final file in chosen?.files ?? const <PlatformFile>[])
        if (file.path case final path?) File(path),
    ];
  }

  /// Copies of what is chosen in Photos, in the order it was tapped.
  static Future<List<File>> fromPhotos() async => [
        for (final file in await ImagePicker().pickMultiVideo())
          File(file.path),
      ];

  /// What a computer or another app has put into the app's own folder. A file
  /// that is still being copied is left out.
  static Future<List<File>> inFolder() async {
    // On a computer this folder is where all its documents are.
    if (isDesktop) return const [];
    try {
      final folder = await getApplicationDocumentsDirectory();
      final files = <File>[];
      await for (final entry
          in folder.list(recursive: true, followLinks: false)) {
        if (entry is! File || !isVideo(entry.path) && !isSubtitles(entry.path)) {
          continue;
        }
        // What was deleted in Files stays in a hidden folder for a while.
        final hidden = path
            .split(path.relative(entry.path, from: folder.path))
            .any((part) => part.startsWith('.'));
        final changed = (await entry.stat()).modified;
        if (!hidden &&
            DateTime.now().difference(changed).abs() > _settledAfter) {
          files.add(entry);
        }
      }
      return files;
    } on FileSystemException catch (e) {
      KazumiLogger().w('VideoFiles: failed to look into the folder', error: e);
      return const [];
    }
  }

  static const _settledAfter = Duration(seconds: 3);

  /// A copy of a file with subtitles. Null when none is chosen.
  static Future<File?> pickSubtitles() async {
    final chosen = await FilePicker.platform.pickFiles(type: FileType.any);
    final place = chosen?.files.firstOrNull?.path;
    if (place == null) return null;
    final file = File(place);
    if (isSubtitles(place)) return file;
    await forget([file]);
    throw const NotSubtitlesException();
  }

  /// Deletes copies that nobody needs any more.
  static Future<void> forget(Iterable<File> copies) async {
    // A computer hands over the files themselves, and nobody asked to have
    // those deleted.
    if (isDesktop) return;
    for (final copy in copies) {
      try {
        await copy.delete();
      } on FileSystemException {
        // It was added in the meantime.
      }
    }
  }
}
