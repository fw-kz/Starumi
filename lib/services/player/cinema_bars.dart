import 'dart:ui' show Size;

/// The black bars that make a video as wide as in the cinema, see
/// assets/shaders/Starumi_Bars.glsl.
abstract final class CinemaBars {
  static const shape = 2.39;

  /// How much of the height each bar covers of a [video] in that size: 0 when
  /// it is as wide already, or so narrow that hardly anything would be left.
  static double partOf(Size video) {
    if (video.isEmpty) return 0;
    final wide = video.width / video.height;
    return wide < 1.6 || wide >= shape - 0.02 ? 0 : (1 - wide / shape) / 2;
  }
}
