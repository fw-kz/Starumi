import 'dart:convert';

import 'package:kazumi/services/player/colour_look.dart';

/// A look on its way to someone else: a `.starlook` file. It is text in JSON,
/// and names every number, so that a later version of the app can add some:
///
///     {"starlook": 1, "name": "Midnight", "strength": 80,
///      "controls": {"exposure": 5}, "bands": {"red": [12, -4, -4]},
///      "curves": {"all": [0, 25, 50, 75, 100]}}
///
/// What isn't there is at rest. See docs/LOOKS.md.
abstract final class LookFile {
  static const extension = 'starlook';

  /// No look comes near it. Anything larger is something else.
  static const mostBytes = 64 * 1024;
  static const _version = 1;
  static const _longestName = 40;

  static String write({
    required String name,
    required ColourGrade grade,
    int strength = 100,
  }) =>
      const JsonEncoder.withIndent('  ').convert({
        extension: _version,
        'name': name,
        if (strength != 100) 'strength': strength,
        'controls': {
          for (final control in ColourControl.values)
            if (grade[control] != 0) control.name: grade[control],
        },
        'bands': {
          for (final band in ColourBand.values)
            if (BandControl.values.any((c) => grade.band(band, c) != 0))
              band.name: [
                for (final control in BandControl.values)
                  grade.band(band, control),
              ],
        },
        'curves': {
          for (final channel in ColourChannel.values)
            if ('${grade.curve(channel)}' != '${ColourGrade.straight}')
              channel.name: grade.curve(channel),
        },
      });

  /// Null for what isn't a look. Numbers that go too far stop at the end, and
  /// what this version doesn't know is left out.
  static ({String name, ColourGrade grade, int strength})? read(String text) {
    final Object? json;
    try {
      json = jsonDecode(text.startsWith('\uFEFF') ? text.substring(1) : text);
    } on FormatException {
      return null;
    }
    if (json is! Map || json[extension] is! int) return null;
    final name = nameFrom('${json['name'] ?? ''}');
    var grade = ColourGrade.none;
    if (json['controls'] case final Map controls) {
      for (final control in ColourControl.values) {
        if (controls[control.name] case final num value when value.isFinite) {
          grade = grade.set(control, value.round());
        }
      }
    }
    if (json['bands'] case final Map bands) {
      for (final band in ColourBand.values) {
        if (_numbers(bands[band.name], BandControl.values.length)
            case final values?) {
          for (final (i, control) in BandControl.values.indexed) {
            grade = grade.setBand(band, control, values[i]);
          }
        }
      }
    }
    if (json['curves'] case final Map curves) {
      for (final channel in ColourChannel.values) {
        if (_numbers(curves[channel.name], ColourGrade.straight.length)
            case final values?) {
          for (final (i, value) in values.indexed) {
            grade = grade.setCurve(channel, i, value);
          }
        }
      }
    }
    // It wouldn't change anything.
    if (grade == ColourGrade.none) return null;
    return (
      name: name.isEmpty ? 'Shared look' : name,
      grade: grade,
      strength: switch (json['strength']) {
        final num value when value.isFinite => value.round().clamp(1, 100),
        _ => 100,
      },
    );
  }

  static List<int>? _numbers(Object? list, int count) =>
      list is List &&
              list.length == count &&
              list.every((value) => value is num && value.isFinite)
          ? [for (final value in list) (value as num).round()]
          : null;

  /// One line, not too long, and nothing that isn't seen.
  static String nameFrom(String text) {
    final clean = text
        .replaceAll(RegExp(r'[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final letters = clean.runes;
    return letters.length <= _longestName
        ? clean
        : String.fromCharCodes(letters.take(_longestName)).trim();
  }

  /// What the file of a look called [name] is called.
  static String fileNameOf(String name) {
    final safe = name
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    return '${safe.isEmpty ? 'Look' : safe}.$extension';
  }
}
