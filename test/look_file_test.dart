import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/player/colour_look.dart';
import 'package:kazumi/services/player/look_file.dart';

void main() {
  test('every look of the app survives the way through a file', () {
    for (final preset in ColourPreset.values) {
      if (preset == ColourPreset.original) continue;
      final found = LookFile.read(LookFile.write(
          name: preset.label, grade: preset.grade, strength: 80))!;
      expect(found.name, preset.label);
      expect(found.strength, 80);
      expect(found.grade, preset.grade, reason: preset.label);
    }
  });

  test('turns away what isn\'t a look', () {
    for (final text in [
      '',
      'hello',
      '[]',
      '{}',
      '{"name": "x", "controls": {"exposure": 5}}',
      '{"starlook": "1", "controls": {"exposure": 5}}',
      // Nothing in it.
      '{"starlook": 1, "name": "x"}',
      '{"starlook": 1, "controls": {"exposure": "5"}}',
    ]) {
      expect(LookFile.read(text), isNull, reason: text);
    }
  });

  test('takes what it knows, within bounds', () {
    final found = LookFile.read('\uFEFF{"starlook": 2, "strength": 900, '
        '"controls": {"exposure": 5000, "glow": -40, "newer": 3, "contrast": 12.4}, '
        '"bands": {"red": [1, 2], "blue": [500, 0, 0]}, "curves": {"all": 5}}')!;
    expect(found.name, 'Shared look');
    expect(found.strength, 100);
    expect(found.grade[ColourControl.exposure], 100);
    expect(found.grade[ColourControl.glow], 0);
    expect(found.grade[ColourControl.contrast], 12);
    expect(found.grade.band(ColourBand.red, BandControl.hue), 0);
    expect(found.grade.band(ColourBand.blue, BandControl.hue), 100);
    expect(found.grade.curve(ColourChannel.all), ColourGrade.straight);
  });

  test('names stay on one line, and files get names that Windows allows', () {
    expect(LookFile.nameFrom('  Mid\nnight\u202E  '), 'Mid night');
    expect(LookFile.nameFrom('x' * 90).length, 40);
    expect(LookFile.fileNameOf('a/b: "c"?'), 'a b c.starlook');
    expect(LookFile.fileNameOf('...'), 'Look.starlook');
    expect(LookFile.fileNameOf('Midnight'), 'Midnight.starlook');
  });

  test('an own look keeps its strength', () {
    final look = OwnLook(
        id: 'own1',
        name: 'Mine',
        grade: ColourPreset.neon.grade,
        strength: 60);
    final back = OwnLook.decodeAll(OwnLook.encodeAll([look])).single;
    expect(back.strength, 60);
    expect(back.look.strength, 60);
    expect(back.grade, look.grade);
  });
}
