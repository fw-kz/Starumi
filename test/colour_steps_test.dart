import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/player/cinema_bars.dart';
import 'package:kazumi/services/player/colour_look.dart';
import 'package:kazumi/services/player/colour_steps.dart';

void main() {
  test('the table fits what the step says about it', () {
    final step = File('assets/shaders/Starumi_Colour.glsl').readAsStringSync();
    for (final (rough, shades) in [(false, 33), (true, 17)]) {
      final lines = ColourSteps.textOf(step, ColourPreset.neon.look,
              rough: rough)
          .split('\n');
      expect(lines[1], '//!SIZE ${shades * shades} ${shades + 1}');
      expect(lines[5].length, shades * shades * (shades + 1) * 8);
      expect(lines[7], startsWith('//!DESC'));
    }
  });

  test('says how strong the effects are', () {
    final look = ColourPreset.retro.look.copyWith(strength: 50);
    final table = ColourSteps.tableOf(look);
    final row = 33 * 33 * 33 * 4;
    expect(table[row + 2],
        (look.grade[ColourControl.grain] / 200 * 255).round());
    expect(table[row + 4],
        (look.grade[ColourControl.vignette] / 200 * 255).round());
  });

  test('writes a new file each time and clears up', () async {
    final folder = await Directory.systemTemp.createTemp('steps');
    addTearDown(() => folder.delete(recursive: true));
    File('assets/shaders/Starumi_Colour.glsl')
        .copySync('${folder.path}/Starumi_Colour.glsl');
    File('${folder.path}/look-1-2.glsl').writeAsStringSync('old');
    final steps = ColourSteps(folder);
    final names = {
      for (var i = 0; i < 9; i++)
        await steps.write(ColourPreset.neon.look, rough: true),
    };
    expect(names, hasLength(9));
    expect(folder.listSync(), hasLength(7));
    expect(File('${folder.path}/look-1-2.glsl').existsSync(), isFalse);
  });

  test('the bars are for a usual video only', () {
    expect(CinemaBars.partOf(const Size(1920, 1080)), closeTo(0.128, 0.001));
    expect(CinemaBars.partOf(const Size(1920, 800)), 0);
    expect(CinemaBars.partOf(const Size(1440, 1080)), 0);
    expect(CinemaBars.partOf(Size.zero), 0);
  });
}
