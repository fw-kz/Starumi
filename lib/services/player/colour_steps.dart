import 'dart:io';
import 'dart:typed_data';

import 'package:kazumi/services/player/colour_look.dart';
import 'package:path/path.dart' as path;

/// Writes a look as a step for the player, which draws the subtitles after it.
class ColourSteps {
  ColourSteps(this._folder);

  final Directory _folder;

  String? _step;
  int _count = 0;
  final _written = <File>[];

  /// [rough] is for a slider on its way. It takes an eighth of the time.
  static Uint8List tableOf(ColourLook look, {bool rough = false}) {
    final shades = rough ? 17 : 33;
    final maths = ColourMaths(look.grade, look.strength);
    final width = shades * shades;
    final pixels = Uint8List(width * (shades + 1) * 4);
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
    // The row below says how strong each effect is, three to a pixel.
    for (final (i, control) in ColourControl.effects.indexed) {
      pixels[(width * shades + i ~/ 3) * 4 + i % 3] =
          (look.grade[control] * look.strength / 10000 * 255).round();
    }
    return pixels;
  }

  static String textOf(String step, ColourLook look, {bool rough = false}) {
    final shades = rough ? 17 : 33;
    const digits = '0123456789abcdef';
    final table = tableOf(look, rough: rough);
    final hex = Uint8List(table.length * 2);
    for (var i = 0; i < table.length; i++) {
      hex[i * 2] = digits.codeUnitAt(table[i] >> 4);
      hex[i * 2 + 1] = digits.codeUnitAt(table[i] & 15);
    }
    return '//!TEXTURE STARUMI_COLOURS\n'
        '//!SIZE ${shades * shades} ${shades + 1}\n'
        '//!FORMAT rgba8\n'
        '//!FILTER LINEAR\n'
        '//!BORDER CLAMP\n'
        '${String.fromCharCodes(hex)}\n\n'
        '${step.substring(step.indexOf('//!DESC'))}';
  }

  /// The name of a new file with [look]. The player remembers what it has read
  /// under a name, so none is used twice.
  Future<String> write(ColourLook look, {bool rough = false}) async {
    if (_step == null) await _tidy();
    final step = _step ??=
        await File(path.join(_folder.path, 'Starumi_Colour.glsl'))
            .readAsString();
    final file = File(path.join(_folder.path, 'look-$pid-${_count++}.glsl'));
    await file.writeAsString(textOf(step, look, rough: rough));
    _written.add(file);
    // The player may still be about to read the last few.
    while (_written.length > 6) {
      await _delete(_written.removeAt(0));
    }
    return path.basename(file.path);
  }

  /// What is left from before.
  Future<void> _tidy() async {
    await for (final entry in _folder.list()) {
      if (entry is File && path.basename(entry.path).startsWith('look-')) {
        await _delete(entry);
      }
    }
  }

  static Future<void> _delete(File file) async {
    try {
      await file.delete();
    } on FileSystemException {
      // Another copy of the app, or none at all.
    }
  }
}
