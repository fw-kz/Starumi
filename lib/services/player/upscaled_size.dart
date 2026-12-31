import 'dart:math';

import 'package:flutter/painting.dart';

/// Below this there is nothing worth enlarging. The shaders that double the
/// picture carry the same number.
const double _worthwhile = 1.05;

/// Keeps a tall video that fills a wide screen from using up the memory.
const double _mostPixels = 6500000;

/// What people call 4K.
const Size fourK = Size(3840, 2160);

/// The size to draw [video] at while it is upscaled and shown in [shown], both
/// in pixels, or null when the size of the video itself is enough.
///
/// Frames are otherwise drawn at the video's own size and stretched to the
/// screen afterwards, which leaves Anime4K nothing to enlarge. Drawn as large
/// as it is shown, every pixel Anime4K makes is one pixel of the screen.
///
/// With [in4K] it is drawn in 4K whatever the screen has. On a smaller one,
/// several of those pixels make up one of the screen, which gives smoother and
/// finer lines. Not more than two each way: the graphics card only looks at
/// that many when it makes the picture smaller.
Size? upscaledSize({
  required Size video,
  required Size shown,
  required BoxFit fit,
  bool in4K = false,
}) {
  if (video.isEmpty || shown.isEmpty || !shown.isFinite) return null;
  final across = shown.width / video.width;
  final down = shown.height / video.height;
  if (fit == BoxFit.fill) {
    return max(across, down) < _worthwhile
        ? null
        : Size(shown.width.roundToDouble(), shown.height.roundToDouble());
  }
  final asShown = fit == BoxFit.cover ? max(across, down) : min(across, down);
  if (in4K) {
    final whole =
        min(fourK.width / video.width, fourK.height / video.height);
    final scale = min(whole, asShown * 2);
    if (scale >= asShown) {
      return scale < _worthwhile
          ? null
          : Size(_even(video.width * scale), _even(video.height * scale));
    }
  }
  final scale = min(
    asShown,
    sqrt((in4K ? fourK.width * fourK.height : _mostPixels) /
        (video.width * video.height)),
  );
  if (scale < _worthwhile) return null;
  return Size(
    _centred(video.width * scale, shown.width),
    _centred(video.height * scale, shown.height),
  );
}

double _even(double length) => (length / 2).roundToDouble() * 2;

/// The whole number nearest to [length] that leaves the same number of pixels
/// on both sides within [space], so that the picture doesn't end up between
/// two pixels of the screen.
double _centred(double length, double space) {
  final whole = space.roundToDouble();
  return whole - 2 * ((whole - length) / 2).roundToDouble();
}

/// [size] as people write it, such as 1920 × 1080.
String pixels(Size size) => '${size.width.toInt()} × ${size.height.toInt()}';

/// A video with black bars, or one that isn't as wide, only fills one side.
bool is4K(Size size) =>
    size.width >= fourK.width || size.height >= fourK.height;
