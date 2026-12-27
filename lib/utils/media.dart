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
  return absolutePaths.join(':');
}
