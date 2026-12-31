import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/player/colour_look.dart';

/// Shows [child] in the colours of [look].
class Coloured extends StatefulWidget {
  const Coloured({
    super.key,
    required this.look,
    required this.child,
    this.isSample = false,
  });

  final ColourLook look;

  /// Whether it is one of several small pictures, for which a rougher table is
  /// good enough. It takes an eighth of the time.
  final bool isSample;
  final Widget child;

  static ui.FragmentProgram? _program;

  /// Whether this device can change colours at all.
  static bool get supported => _program != null;

  /// Call once before the first frame.
  static Future<void> load() async {
    if (!ui.ImageFilter.isShaderFilterSupported) return;
    try {
      _program = await ui.FragmentProgram.fromAsset('shaders/colour.frag');
    } catch (e) {
      KazumiLogger().w('Coloured: shader unavailable', error: e);
    }
  }

  /// What becomes of each colour, in slices of blue beside each other.
  static ui.Image _tableOf(ColourLook look, {bool isSample = false}) {
    final shades = isSample ? 17 : 33;
    final maths = ColourMaths(look.grade, look.strength);
    final pixels = Uint8List(shades * shades * shades * 4);
    final c = List<double>.filled(3, 0);
    for (var g = 0; g < shades; g++) {
      for (var b = 0; b < shades; b++) {
        for (var r = 0; r < shades; r++) {
          c[0] = r / (shades - 1);
          c[1] = g / (shades - 1);
          c[2] = b / (shades - 1);
          maths.apply(c);
          final at = ((g * shades + b) * shades + r) * 4;
          for (var i = 0; i < 3; i++) {
            pixels[at + i] = (c[i] * 255).round();
          }
          pixels[at + 3] = 255;
        }
      }
    }
    return ui.decodeImageFromPixelsSync(
        pixels, shades * shades, shades, ui.PixelFormat.rgba8888);
  }

  static void _set(ui.FragmentShader shader, ColourLook look, ui.Image table) {
    shader.setFloat(2 + ColourControl.effects.length, table.height.toDouble());
    for (final (i, control) in ColourControl.effects.indexed) {
      // The engine fills the first two with the size of the picture.
      shader.setFloat(i + 2, look.grade[control] * look.strength / 10000);
    }
    shader.setImageSampler(1, table, filterQuality: FilterQuality.low);
  }

  /// The same colours for a [png] that is to be kept.
  /// [bar] is how much of its height a black bar covers above and below.
  static Future<Uint8List> paint(Uint8List png, ColourLook look,
      {double bar = 0}) async {
    final program = _program;
    if (program == null || (look.isOriginal && bar == 0)) return png;
    final codec = await ui.instantiateImageCodec(png);
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    final size = Size(image.width.toDouble(), image.height.toDouble());
    final table = _tableOf(look);
    final shader = program.fragmentShader()
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setImageSampler(0, image, filterQuality: FilterQuality.low);
    _set(shader, look, table);
    final recorder = ui.PictureRecorder();
    final black = Paint()..color = const Color(0xFF000000);
    final high = (size.height * bar).roundToDouble();
    final canvas = Canvas(recorder)
      ..drawRect(Offset.zero & size, Paint()..shader = shader);
    if (bar > 0) {
      canvas
        ..drawRect(Offset.zero & Size(size.width, high), black)
        ..drawRect(
            Offset(0, size.height - high) & Size(size.width, high), black);
    }
    final picture = recorder.endRecording();
    final painted = await picture.toImage(image.width, image.height);
    try {
      final data = await painted.toByteData(format: ui.ImageByteFormat.png);
      return data == null ? png : Uint8List.sublistView(data);
    } finally {
      painted.dispose();
      picture.dispose();
      shader.dispose();
      table.dispose();
      image.dispose();
    }
  }

  @override
  State<Coloured> createState() => _ColouredState();
}

class _ColouredState extends State<Coloured> {
  final ui.FragmentShader? _shader = Coloured._program?.fragmentShader();

  /// Worked out anew only when the look changes, not for each picture.
  ui.Image? _table;
  ColourLook? _tableLook;

  ui.Image get _currentTable {
    final look = widget.look;
    if (_table case final table?
        when _tableLook?.grade == look.grade &&
            _tableLook?.strength == look.strength) {
      return table;
    }
    _table?.dispose();
    _tableLook = look;
    return _table = Coloured._tableOf(look, isSample: widget.isSample);
  }

  @override
  void dispose() {
    _shader?.dispose();
    _table?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shader = _shader;
    if (shader == null) return widget.child;
    Coloured._set(shader, widget.look, _currentTable);
    return ImageFiltered(
      // Off rather than gone, so that the video keeps its place in the tree.
      enabled: !widget.look.isOriginal,
      imageFilter: ui.ImageFilter.shader(shader),
      child: widget.child,
    );
  }
}
