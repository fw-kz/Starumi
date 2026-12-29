import 'dart:io';
import 'dart:typed_data';

import 'package:kazumi/utils/platform.dart';
import 'package:path/path.dart' as p;
import 'package:saver_gallery/saver_gallery.dart';

/// Puts [picture] in the photo library, or in a folder among the pictures of a
/// computer. Tells what went wrong, or null.
Future<String?> savePicture(
  Uint8List picture, {
  required String name,
  String extension = 'png',
}) async {
  if (!isDesktop) {
    final result = await SaverGallery.saveImage(
      picture,
      fileName: name,
      extension: extension,
      skipIfExists: false,
    );
    return result.isSuccess ? null : result.errorMessage ?? 'no reason given';
  }
  final home =
      Platform.environment['USERPROFILE'] ??
      Platform.environment['HOME'] ??
      Directory.current.path;
  // Windows can keep the pictures in OneDrive.
  final cloud = Platform.environment['OneDrive'];
  final parent =
      cloud != null && Directory(p.join(cloud, 'Pictures')).existsSync()
      ? cloud
      : home;
  final folder = Directory(p.join(parent, 'Pictures', 'Starumi'));
  await folder.create(recursive: true);
  await File(p.join(folder.path, '$name.$extension')).writeAsBytes(picture);
  return null;
}
