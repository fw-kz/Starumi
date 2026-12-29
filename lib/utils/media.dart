import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

Future<String> getPlayerTempPath() async {
  final directory = await getTemporaryDirectory();
  return directory.path;
}

Future<String> getPlayerShaderCachePath() async {
  final directory = await getApplicationCacheDirectory();
  return directory.path;
}

String buildShadersAbsolutePath(String baseDirectory, List<String> shaders) {
  final absolutePaths = shaders.map((shader) {
    return path.join(baseDirectory, shader);
  }).toList();
  // On Windows a colon is a part of the address of a file.
  return absolutePaths.join(Platform.isWindows ? ';' : ':');
}
