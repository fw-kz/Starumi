import 'dart:convert';
import 'dart:math' as math;

/// What can be changed about a picture. Each goes from -[ColourGrade.range] to
/// [ColourGrade.range], or from 0 when there is no opposite.
enum ColourControl {
  exposure('Exposure'),
  contrast('Contrast'),
  highlights('Highlights'),
  shadows('Shadows'),
  whites('Whites'),
  blacks('Blacks'),
  fade('Fade', oneWay: true),
  warmth('Warmth'),
  tint('Tint'),
  saturation('Saturation'),
  vibrance('Vibrance'),
  split('Orange and blue', oneWay: true),
  skin('Soft skin'),
  sharpness('Sharpness', oneWay: true),
  glow('Glow', oneWay: true),
  grain('Grain', oneWay: true),
  vignette('Vignette', oneWay: true);

  const ColourControl(this.label, {this.oneWay = false});

  final String label;
  final bool oneWay;

  int get min => oneWay ? 0 : -ColourGrade.range;

  static const light = [
    exposure,
    contrast,
    highlights,
    shadows,
    whites,
    blacks,
    fade,
  ];
  static const colour = [warmth, tint, saturation, vibrance, split, skin];
  static const effects = [sharpness, glow, grain, vignette];
}

/// The colours that can be changed on their own, by where they are on the
/// colour wheel. Skin is mostly orange.
enum ColourBand {
  red('Red', 0),
  orange('Orange and skin', 28),
  yellow('Yellow', 56),
  green('Green', 120),
  aqua('Aqua', 180),
  blue('Blue', 222),
  purple('Purple', 270),
  pink('Pink', 318);

  const ColourBand(this.label, this.hue);

  final String label;
  final double hue;
}

/// What can be changed about a [ColourBand].
enum BandControl {
  hue('Hue'),
  saturation('Saturation'),
  light('Brightness');

  const BandControl(this.label);

  final String label;
}

/// What a curve changes.
enum ColourChannel {
  all('All'),
  red('Red'),
  green('Green'),
  blue('Blue');

  const ColourChannel(this.label);

  final String label;
}

/// Every number that changes the colours of a picture. All of them at their
/// rest leave it as it is.
class ColourGrade {
  const ColourGrade._(this._controls, this._bands, this._curves);

  factory ColourGrade(
    Map<ColourControl, int> controls, {
    Map<ColourBand, (int hue, int saturation, int light)> bands = const {},
    Map<ColourChannel, List<int>> curves = const {},
  }) =>
      ColourGrade._(
        [for (final control in ColourControl.values) controls[control] ?? 0],
        [
          for (final band in ColourBand.values)
            ...switch (bands[band]) {
              (final hue, final saturation, final light) => [
                  hue,
                  saturation,
                  light,
                ],
              null => const [0, 0, 0],
            },
        ],
        [
          for (final channel in ColourChannel.values)
            ...curves[channel] ?? straight,
        ],
      );

  static const range = 100;

  /// How bright a curve makes black, white, and the three shades between them.
  static const straight = [0, 25, 50, 75, 100];

  static final none = ColourGrade(const {});

  final List<int> _controls;
  final List<int> _bands;
  final List<int> _curves;

  int operator [](ColourControl control) => _controls[control.index];

  int band(ColourBand band, BandControl control) =>
      _bands[band.index * BandControl.values.length + control.index];

  List<int> curve(ColourChannel channel) {
    final start = channel.index * straight.length;
    return _curves.sublist(start, start + straight.length);
  }

  static List<int> _put(List<int> list, int index, int value) =>
      [...list]..[index] = value;

  ColourGrade set(ColourControl control, int value) => ColourGrade._(
      _put(_controls, control.index, value.clamp(control.min, range)),
      _bands,
      _curves);

  ColourGrade setBand(ColourBand band, BandControl control, int value) =>
      ColourGrade._(
          _controls,
          _put(_bands, band.index * BandControl.values.length + control.index,
              value.clamp(-range, range)),
          _curves);

  ColourGrade setCurve(ColourChannel channel, int point, int value) =>
      ColourGrade._(
          _controls,
          _bands,
          _put(_curves, channel.index * straight.length + point,
              value.clamp(0, 100)));

  /// Takes the [controls], or everything of one kind, back to how [from] has
  /// it.
  ColourGrade reset(ColourGrade from, Iterable<ColourControl> controls) {
    var next = this;
    for (final control in controls) {
      next = next.set(control, from[control]);
    }
    return next;
  }

  ColourGrade resetBands(ColourGrade from) =>
      ColourGrade._(_controls, from._bands, _curves);
  ColourGrade resetCurves(ColourGrade from) =>
      ColourGrade._(_controls, _bands, from._curves);

  bool sameControls(ColourGrade other, Iterable<ColourControl> controls) =>
      controls.every((control) => this[control] == other[control]);
  bool sameBands(ColourGrade other) => _same(_bands, other._bands);
  bool sameCurves(ColourGrade other) => _same(_curves, other._curves);

  /// Whether nothing but the effects is left, which don't change a colour.
  bool get keepsColours =>
      sameControls(none, ColourControl.light) &&
      sameControls(none, ColourControl.colour) &&
      sameBands(none) &&
      sameCurves(none);

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  List<int> toJson() => [..._controls, ..._bands, ..._curves];

  /// Null for what isn't one.
  static ColourGrade? fromJson(Object? json) {
    // Until 1.5.1 there was nothing for skin.
    if (json is List && json.length == none.toJson().length - 1) {
      json = [...json]..insert(ColourControl.skin.index, 0);
    }
    final counts = [
      ColourControl.values.length,
      ColourBand.values.length * BandControl.values.length,
      ColourChannel.values.length * straight.length,
    ];
    if (json is! List ||
        json.length != counts[0] + counts[1] + counts[2] ||
        json.any((value) => value is! int)) {
      return null;
    }
    final numbers = json.cast<int>();
    final bands = counts[0] + counts[1];
    return ColourGrade._(
      [
        for (final control in ColourControl.values)
          numbers[control.index].clamp(control.min, range),
      ],
      [
        for (final value in numbers.sublist(counts[0], bands))
          value.clamp(-range, range),
      ],
      [for (final value in numbers.sublist(bands)) value.clamp(0, 100)],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ColourGrade &&
      _same(other._controls, _controls) &&
      _same(other._bands, _bands) &&
      _same(other._curves, _curves);

  @override
  int get hashCode => Object.hash(Object.hashAll(_controls),
      Object.hashAll(_bands), Object.hashAll(_curves));
}

/// The looks that come with the app. The names are stored, so they stay.
enum ColourPreset {
  original('Original'),
  starlit('Starlit'),
  solstice('Solstice'),
  comet('Comet'),
  supernova('Supernova'),
  moondust('Moondust'),
  dark('Eclipse'),
  natural('Natural'),
  clear('Crisp'),
  vivid('Vivid'),
  electric('Electric'),
  cartoon('Cartoon'),
  hdr('HDR'),
  night('Night'),
  neon('Neon'),
  sunset('Sunset'),
  dream('Dream'),
  pastel('Pastel'),
  cinema('Cinema'),
  blockbuster('Orange and blue'),
  warm('Warm'),
  cool('Cool'),
  bright('Bright'),
  retro('Retro'),
  noir('Black and white');

  const ColourPreset(this.label);

  final String label;

  ColourGrade get grade => _grades[this]!;

  ColourLook get look => ColourLook(source: name, base: grade, grade: grade);
}

typedef _C = ColourControl;
typedef _B = ColourBand;

/// Blacks with some navy in them and whites with some cream, which is what
/// holds the colours of an edit together.
const _film = {
  ColourChannel.red: [2, 23, 50, 76, 99],
  ColourChannel.green: [4, 25, 50, 75, 98],
  ColourChannel.blue: [7, 28, 51, 74, 95],
};

/// Skies towards teal, reds towards rust, and quiet greens, so that nothing
/// competes with the faces.
const _palette = {
  _B.red: (12, -4, -4),
  _B.orange: (-4, -4, -2),
  _B.yellow: (-22, -10, 0),
  _B.green: (24, -40, -8),
  _B.aqua: (4, 0, -4),
  _B.blue: (-25, 0, -8),
  _B.purple: (-14, -18, 0),
  _B.pink: (14, -14, 4),
};

final _grades = <ColourPreset, ColourGrade>{
  ColourPreset.original: ColourGrade.none,
  // The colour correction that anime edits are known for: pale, creamy skin,
  // deep blacks, teal skies, soft light on clean lines.
  ColourPreset.starlit: ColourGrade(const {
    _C.exposure: 5,
    _C.contrast: 32,
    _C.highlights: -20,
    _C.shadows: 6,
    _C.blacks: -8,
    _C.vibrance: 10,
    _C.skin: 62,
    _C.sharpness: 45,
    _C.glow: 16,
  }, bands: _palette, curves: _film),
  // The same in the warm light of an evening.
  ColourPreset.solstice: ColourGrade(const {
    _C.exposure: 9,
    _C.contrast: 26,
    _C.highlights: -16,
    _C.shadows: 8,
    _C.blacks: -4,
    _C.warmth: 26,
    _C.vibrance: 6,
    _C.skin: 78,
    _C.sharpness: 35,
    _C.glow: 26,
  }, bands: _palette, curves: const {
    ColourChannel.red: [6, 27, 53, 78, 100],
    ColourChannel.green: [4, 25, 50, 75, 98],
    ColourChannel.blue: [5, 23, 46, 69, 90],
  }),
  // Steel blue and almost white skin.
  ColourPreset.comet: ColourGrade(const {
    _C.exposure: 4,
    _C.contrast: 34,
    _C.highlights: -12,
    _C.blacks: -6,
    _C.warmth: -34,
    _C.saturation: -20,
    _C.skin: 90,
    _C.sharpness: 45,
    _C.glow: 24,
  }, bands: const {
    _B.red: (8, -14, -6),
    _B.orange: (0, -26, 4),
    _B.yellow: (-20, -30, 4),
    _B.green: (40, -52, -8),
    _B.blue: (-24, -4, -4),
    _B.purple: (-24, -26, 0),
    _B.pink: (8, -26, 4),
  }, curves: const {
    ColourChannel.red: [2, 21, 47, 75, 98],
    ColourChannel.green: [4, 25, 50, 76, 99],
    ColourChannel.blue: [9, 31, 55, 79, 100],
  }),
  // Bright light that spills over the lines, and rich blues and purples.
  ColourPreset.supernova: ColourGrade(const {
    _C.exposure: 10,
    _C.contrast: 44,
    _C.highlights: 10,
    _C.blacks: -12,
    _C.vibrance: 34,
    _C.saturation: 6,
    _C.skin: 56,
    _C.sharpness: 60,
    _C.glow: 46,
  }, bands: const {
    _B.red: (6, 4, -4),
    _B.orange: (-6, 4, 0),
    _B.yellow: (-14, 0, 4),
    _B.green: (18, -26, -6),
    _B.blue: (-22, 12, -4),
    _B.purple: (4, 10, 4),
    _B.pink: (4, 4, 4),
  }, curves: _film),
  // Old paper and grey green, with only a little of each colour left.
  ColourPreset.moondust: ColourGrade(const {
    _C.contrast: 30,
    _C.highlights: -18,
    _C.blacks: -4,
    _C.saturation: -30,
    _C.skin: 54,
    _C.sharpness: 45,
    _C.glow: 14,
    _C.grain: 8,
    _C.vignette: 10,
  }, bands: _palette, curves: const {
    ColourChannel.red: [3, 23, 49, 76, 98],
    ColourChannel.green: [6, 27, 52, 76, 97],
    ColourChannel.blue: [7, 26, 48, 70, 90],
  }),
  // Night colours at any time of the day: only the light is left.
  ColourPreset.dark: ColourGrade(const {
    _C.exposure: -30,
    _C.contrast: 46,
    _C.highlights: 14,
    _C.blacks: -14,
    _C.warmth: -8,
    _C.saturation: -14,
    _C.vibrance: 12,
    _C.skin: 44,
    _C.sharpness: 45,
    _C.glow: 18,
    _C.vignette: 28,
  }, bands: _palette, curves: _film),
  ColourPreset.natural: ColourGrade(const {
    _C.contrast: 16,
    _C.highlights: -8,
    _C.vibrance: 12,
    _C.blacks: -5,
    _C.skin: 24,
    _C.sharpness: 15,
  }, bands: const {
    _B.green: (8, -12, -2),
    _B.blue: (-10, 0, 0),
  }),
  // What anime editors call "4K": hard edges and clean, deep colour.
  ColourPreset.clear: ColourGrade(const {
    _C.exposure: 5,
    _C.contrast: 30,
    _C.highlights: -14,
    _C.whites: 6,
    _C.blacks: -12,
    _C.vibrance: 20,
    _C.skin: 40,
    _C.sharpness: 65,
    _C.glow: 8,
  }, bands: const {
    _B.red: (8, 0, -2),
    _B.green: (14, -20, -4),
    _B.blue: (-18, 4, -2),
    _B.yellow: (-10, 0, 0),
  }),
  ColourPreset.vivid: ColourGrade(const {
    _C.exposure: 3,
    _C.contrast: 32,
    _C.vibrance: 42,
    _C.saturation: 8,
    _C.blacks: -9,
    _C.skin: 34,
    _C.sharpness: 30,
  }, bands: const {
    _B.red: (6, 0, 0),
    _B.green: (12, -16, -4),
    _B.blue: (-16, 6, -2),
  }),
  // As bright as a poster, with blue skies that shine.
  ColourPreset.electric: ColourGrade(const {
    _C.exposure: 6,
    _C.contrast: 40,
    _C.shadows: 8,
    _C.saturation: 16,
    _C.vibrance: 46,
    _C.skin: 44,
    _C.sharpness: 45,
    _C.glow: 24,
  }, bands: const {
    _B.blue: (-22, 18, 0),
    _B.purple: (6, 12, 4),
    _B.pink: (6, 12, 4),
    _B.green: (16, -12, 0),
  }, curves: const {
    ColourChannel.blue: [6, 28, 52, 76, 98],
  }),
  // Flat shades far apart from each other, and firm lines.
  ColourPreset.cartoon: ColourGrade(const {
    _C.exposure: 10,
    _C.contrast: 22,
    _C.highlights: 12,
    _C.shadows: 22,
    _C.saturation: 10,
    _C.vibrance: 30,
    _C.skin: 26,
    _C.sharpness: 75,
  }, bands: const {
    _B.blue: (-12, 0, 2),
    _B.green: (6, -8, 0),
  }),
  // Light into the shadows and detail into the highlights.
  ColourPreset.hdr: ColourGrade(const {
    _C.contrast: 24,
    _C.highlights: -40,
    _C.shadows: 36,
    _C.whites: 18,
    _C.blacks: -16,
    _C.vibrance: 26,
    _C.skin: 34,
    _C.sharpness: 55,
    _C.glow: 16,
  }, bands: _palette),
  ColourPreset.night: ColourGrade(const {
    _C.exposure: -14,
    _C.contrast: 30,
    _C.warmth: -44,
    _C.blacks: -8,
    _C.vibrance: 8,
    _C.skin: 34,
    _C.glow: 24,
    _C.vignette: 20,
  }, bands: const {
    _B.blue: (-18, 8, -4),
    _B.green: (40, -30, -8),
    _B.orange: (0, 6, 8),
    _B.yellow: (-14, 6, 8),
  }, curves: const {
    ColourChannel.red: [1, 21, 47, 75, 99],
    ColourChannel.blue: [9, 32, 55, 78, 100],
  }),
  ColourPreset.neon: ColourGrade(const {
    _C.exposure: -12,
    _C.contrast: 38,
    _C.tint: 34,
    _C.warmth: -18,
    _C.saturation: 8,
    _C.vibrance: 38,
    _C.skin: 30,
    _C.glow: 48,
    _C.blacks: -10,
  }, bands: const {
    _B.aqua: (4, 24, 6),
    _B.blue: (10, 18, 4),
    _B.purple: (8, 22, 8),
    _B.pink: (0, 22, 8),
    _B.green: (30, -8, -6),
  }, curves: const {
    ColourChannel.red: [4, 25, 50, 75, 100],
    ColourChannel.blue: [10, 31, 54, 77, 100],
  }),
  ColourPreset.sunset: ColourGrade(const {
    _C.exposure: 3,
    _C.contrast: 24,
    _C.highlights: -14,
    _C.warmth: 46,
    _C.tint: 9,
    _C.vibrance: 12,
    _C.split: 24,
    _C.skin: 30,
    _C.glow: 28,
  }, bands: const {
    _B.yellow: (-22, 6, 0),
    _B.orange: (-6, 0, 0),
    _B.green: (-24, -30, -6),
    _B.blue: (-20, -20, -4),
  }),
  ColourPreset.dream: ColourGrade(const {
    _C.exposure: 13,
    _C.contrast: -6,
    _C.highlights: 6,
    _C.shadows: 16,
    _C.fade: 16,
    _C.warmth: 8,
    _C.tint: 10,
    _C.vibrance: 8,
    _C.skin: 54,
    _C.glow: 66,
  }, bands: _palette),
  ColourPreset.pastel: ColourGrade(const {
    _C.exposure: 20,
    _C.contrast: -16,
    _C.shadows: 22,
    _C.fade: 24,
    _C.tint: 7,
    _C.saturation: -16,
    _C.vibrance: 18,
    _C.skin: 46,
    _C.glow: 16,
  }, bands: const {
    _B.blue: (-20, 0, 8),
    _B.green: (20, -14, 6),
  }),
  ColourPreset.cinema: ColourGrade(const {
    _C.contrast: 38,
    _C.highlights: -14,
    _C.warmth: 8,
    _C.saturation: -12,
    _C.split: 44,
    _C.blacks: -4,
    _C.skin: 24,
    _C.glow: 12,
    _C.vignette: 18,
  }, bands: _palette, curves: _film),
  ColourPreset.blockbuster: ColourGrade(const {
    _C.contrast: 32,
    _C.highlights: -10,
    _C.vibrance: 14,
    _C.split: 92,
    _C.blacks: -8,
    _C.sharpness: 30,
  }, bands: const {
    _B.green: (40, -30, -6),
    _B.blue: (-34, 4, -6),
    _B.purple: (-30, -20, -4),
    _B.yellow: (-24, 0, 0),
    _B.red: (10, 0, 0),
  }),
  ColourPreset.warm: ColourGrade(const {
    _C.contrast: 18,
    _C.highlights: -8,
    _C.warmth: 38,
    _C.vibrance: 12,
    _C.blacks: -3,
    _C.skin: 28,
    _C.glow: 10,
  }),
  ColourPreset.cool: ColourGrade(const {
    _C.contrast: 22,
    _C.highlights: -8,
    _C.warmth: -34,
    _C.vibrance: 10,
    _C.blacks: -5,
    _C.skin: 28,
  }, bands: const {
    _B.blue: (-20, 0, 0),
  }),
  ColourPreset.bright: ColourGrade(const {
    _C.exposure: 24,
    _C.contrast: 16,
    _C.shadows: 20,
    _C.vibrance: 18,
    _C.skin: 34,
  }),
  ColourPreset.retro: ColourGrade(const {
    _C.contrast: 10,
    _C.fade: 34,
    _C.warmth: 28,
    _C.tint: -6,
    _C.saturation: -18,
    _C.split: 36,
    _C.grain: 34,
    _C.vignette: 18,
  }, bands: _palette),
  ColourPreset.noir: ColourGrade(const {
    _C.contrast: 44,
    _C.highlights: -8,
    _C.saturation: -100,
    _C.blacks: -10,
    _C.skin: 40,
    _C.glow: 14,
    _C.grain: 22,
    _C.vignette: 26,
  }),
};

/// The colours a video is shown in: a preset or a look of someone's own, what
/// was changed about it, and how much of all that there is.
class ColourLook {
  const ColourLook({
    required this.source,
    required this.base,
    required this.grade,
    this.strength = 100,
  });

  static final original = ColourPreset.original.look;

  /// The name of a [ColourPreset], or the [OwnLook.id] of an own one.
  final String source;

  /// How the look was before anything was changed. It stays even when the own
  /// look it came from is deleted.
  final ColourGrade base;
  final ColourGrade grade;

  /// In per cent, between the picture as it is and the whole look.
  final int strength;

  /// Whether the video stays as it is.
  bool get isOriginal => strength == 0 || grade == ColourGrade.none;

  /// Whether something was changed since the look was chosen.
  bool get isAdjusted => grade != base || strength != 100;

  ColourLook copyWith({ColourGrade? grade, int? strength}) => ColourLook(
        source: source,
        base: base,
        grade: grade ?? this.grade,
        strength: (strength ?? this.strength).clamp(0, 100),
      );

  ColourLook reset() => ColourLook(source: source, base: base, grade: base);

  String encode() => jsonEncode({
        'source': source,
        'base': base.toJson(),
        if (grade != base) 'grade': grade.toJson(),
        if (strength != 100) 'strength': strength,
      });

  /// Reads what [encode] wrote. Anything else is the original.
  static ColourLook decode(String text) {
    if (text.isEmpty) return original;
    // Until 0.9 it was the name of a preset and four sliders, of which only the
    // name still means the same.
    final named = ColourPreset.values.asNameMap()[text.split(' ').first];
    if (named != null) return named.look;
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return original;
    }
    if (json case {'source': final String source, 'base': final Object base}) {
      // A look of the app that wasn't changed follows when the app's does.
      final preset = json['grade'] == null
          ? ColourPreset.values.asNameMap()[source]
          : null;
      final from = preset?.grade ?? ColourGrade.fromJson(base);
      if (from == null) return original;
      return ColourLook(
        source: source,
        base: from,
        grade: ColourGrade.fromJson(json['grade']) ?? from,
        strength: switch (json['strength']) {
          final int value => value.clamp(0, 100),
          _ => 100,
        },
      );
    }
    return original;
  }

  @override
  bool operator ==(Object other) =>
      other is ColourLook &&
      other.source == source &&
      other.base == base &&
      other.grade == grade &&
      other.strength == strength;

  @override
  int get hashCode => Object.hash(source, base, grade, strength);
}

/// A look that someone has made and named.
class OwnLook {
  const OwnLook({
    required this.id,
    required this.name,
    required this.grade,
    this.strength = 100,
  });

  final String id;
  final String name;
  final ColourGrade grade;

  /// How much of it there is at first.
  final int strength;

  ColourLook get look =>
      ColourLook(source: id, base: grade, grade: grade, strength: strength);

  OwnLook copyWith({String? name, ColourGrade? grade, int? strength}) =>
      OwnLook(
        id: id,
        name: name ?? this.name,
        grade: grade ?? this.grade,
        strength: strength ?? this.strength,
      );

  static String encodeAll(List<OwnLook> looks) => jsonEncode([
        for (final look in looks)
          {
            'id': look.id,
            'name': look.name,
            'grade': look.grade.toJson(),
            if (look.strength != 100) 'strength': look.strength,
          },
      ]);

  /// Reads what [encodeAll] wrote, without what can't be read.
  static List<OwnLook> decodeAll(String text) {
    if (text.isEmpty) return const [];
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return const [];
    }
    return [
      if (json is List)
        for (final item in json)
          if (item case {'id': final String id, 'name': final String name})
            if (ColourGrade.fromJson(item['grade']) case final grade?)
              OwnLook(
                id: id,
                name: name,
                grade: grade,
                strength: switch (item['strength']) {
                  final int value => value.clamp(1, 100),
                  _ => 100,
                },
              ),
    ];
  }
}

/// A curve through five points that never swings past them.
double Function(double) curveThrough(List<int> points) {
  final y = [for (final point in points) point / 100];
  const n = 5, h = 0.25;
  final slope = [for (var i = 0; i < n - 1; i++) (y[i + 1] - y[i]) / h];
  final m = List<double>.filled(n, 0);
  m[0] = slope.first;
  m[n - 1] = slope.last;
  for (var i = 1; i < n - 1; i++) {
    final a = slope[i - 1], b = slope[i];
    m[i] = a * b <= 0 ? 0 : 2 * a * b / (a + b);
  }
  return (x) {
    final at = x.clamp(0.0, 1.0) / h;
    final i = math.min(at.floor(), n - 2);
    final t = at - i, t2 = t * t, t3 = t2 * t;
    return ((2 * t3 - 3 * t2 + 1) * y[i] +
            (t3 - 2 * t2 + t) * h * m[i] +
            (3 * t2 - 2 * t3) * y[i + 1] +
            (t3 - t2) * h * m[i + 1])
        .clamp(0.0, 1.0);
  };
}

/// Works out what a [ColourGrade] makes of a colour. It is only done for the
/// corners of a cube of colours, which the graphics chip then looks up for
/// every pixel. So it takes no more of its time however much was changed.
class ColourMaths {
  ColourMaths(this._grade, int strength)
      : _strength = strength / 100,
        _curveOf = [
          for (final channel in ColourChannel.values)
            curveThrough(_grade.curve(channel)),
        ],
        _hasCurves = !_grade.sameCurves(ColourGrade.none),
        _hasBands = !_grade.sameBands(ColourGrade.none);

  final ColourGrade _grade;
  final double _strength;
  final List<double Function(double)> _curveOf;
  final bool _hasCurves;
  final bool _hasBands;

  late final double _exposure = _of(ColourControl.exposure);
  late final double _contrast = _of(ColourControl.contrast);
  late final double _highlights = _of(ColourControl.highlights);
  late final double _shadows = _of(ColourControl.shadows);
  late final double _whites = _of(ColourControl.whites);
  late final double _blacks = _of(ColourControl.blacks);
  late final double _fade = _of(ColourControl.fade);
  late final double _warmth = _of(ColourControl.warmth);
  late final double _tint = _of(ColourControl.tint);
  late final double _saturation = _of(ColourControl.saturation);
  late final double _vibrance = _of(ColourControl.vibrance);
  late final double _split = _of(ColourControl.split);
  late final double _skin = _of(ColourControl.skin);

  double _of(ColourControl control) =>
      _grade[control] / ColourGrade.range;

  static double _luma(double r, double g, double b) =>
      0.2126 * r + 0.7152 * g + 0.0722 * b;

  static double _step(double from, double to, double x) {
    final t = ((x - from) / (to - from)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  /// The light [t] with everything but the curves.
  double _light(double t) {
    if (_exposure > 0) {
      t = 1 - math.pow(1 - t, 1 + 0.9 * _exposure).toDouble();
    } else if (_exposure < 0) {
      t *= math.pow(2, 1.1 * _exposure);
    }
    // Black keeps to itself, and goes grey only with the fade.
    if (_blacks < 0) {
      final black = -0.13 * _blacks;
      t = math.max(t - black, 0) / (1 - black);
    } else if (_blacks > 0) {
      t += 0.5 * _blacks * t * math.pow(1 - t, 6);
    }
    final dark = 1 - t;
    t += _shadows * t * dark * dark * dark * (_shadows > 0 ? 1.6 : 0.9);
    t += _highlights * (1 - t) * t * t * t * (_highlights > 0 ? 1.6 : 0.95);
    if (_whites > 0) {
      t = math.min(t * (1 + 0.16 * _whites), 1);
    } else {
      t *= 1 + 0.2 * _whites * t;
    }
    const pivot = 0.42;
    final power = 1 + _contrast * (_contrast > 0 ? 0.75 : 0.5);
    t = t.clamp(0.0, 1.0);
    return t < pivot
        ? pivot * math.pow(t / pivot, power)
        : 1 - (1 - pivot) * math.pow((1 - t) / (1 - pivot), power);
  }

  /// Changes [out], which holds red, green and blue from 0 to 1.
  void apply(List<double> out) {
    final r0 = out[0], g0 = out[1], b0 = out[2];
    var r = r0, g = g0, b = b0;

    // Weakest on strong colours, so that yellow fire doesn't turn green.
    if (_warmth != 0 || _tint != 0) {
      final top = math.max(r, math.max(g, b));
      final strong =
          (top - math.min(r, math.min(g, b))) / math.max(top, 0.001);
      final weight = math.pow(1 - strong, 1.2);
      final before = _luma(r, g, b);
      r *= 1 + weight * (0.15 * _warmth + 0.06 * _tint);
      g *= 1 + weight * (-0.015 * _warmth - 0.11 * _tint);
      b *= 1 + weight * (-0.21 * _warmth + 0.07 * _tint);
      final keep = before / math.max(_luma(r, g, b), 0.0001);
      r *= keep;
      g *= keep;
      b *= keep;
    }

    // Light and contrast change how bright it is, and the colour follows.
    var before = _luma(r, g, b);
    var t = _light(before.clamp(0.0, 1.0));
    if (before > 0.001) {
      final by = t / before;
      r *= by;
      g *= by;
      b *= by;
    } else {
      r = g = b = t;
    }

    if (_hasCurves) {
      final all = _curveOf[0];
      r = _curveOf[1](all(r));
      g = _curveOf[2](all(g));
      b = _curveOf[3](all(b));
      t = _luma(r, g, b);
    }

    if (_hasBands) {
      (r, g, b) = _mixed(r, g, b);
      t = _luma(r, g, b);
    }

    if (_skin != 0) {
      (r, g, b) = _fair(r, g, b);
      t = _luma(r, g, b);
    }

    final top = math.max(r, math.max(g, b));
    final strong = (top - math.min(r, math.min(g, b))) / math.max(top, 0.001);
    final more = _vibrance > 0
        ? _vibrance *
            1.1 *
            (1 - strong) *
            (1 - strong) *
            _step(0, 0.12, strong)
        : _vibrance * 0.8 * (1 - 0.6 * strong);
    final by = math.max(
        1 + (_saturation > 0 ? 0.8 : 1) * _saturation + more, 0.0);
    r = t + (r - t) * by;
    g = t + (g - t) * by;
    b = t + (b - t) * by;

    if (_split > 0) {
      final low = (1 - t) * (1 - t) * _step(0, 0.12, t), high = t * t;
      r += _split * (-0.036 * low + 0.05 * high);
      g += _split * (0.004 * low + 0.013 * high);
      b += _split * (0.052 * low - 0.052 * high);
    }
    if (_fade > 0) {
      final grey = 0.16 * _fade;
      r = grey + r * (1 - grey);
      g = grey + g * (1 - grey);
      b = grey + b * (1 - grey);
    }

    // What the screen can't show loses colour instead of brightness.
    t = _luma(r, g, b).clamp(0.0, 1.0);
    final over = math.max(r, math.max(g, b)) - t;
    final under = t - math.min(r, math.min(g, b));
    final fits = math.min(
        1.0,
        math.min((1 - t) / math.max(over, 0.00001),
            t / math.max(under, 0.00001)));
    double end(double c, double from) =>
        from + ((t + (c - t) * fits).clamp(0.0, 1.0) - from) * _strength;
    out[0] = end(r, r0);
    out[1] = end(g, g0);
    out[2] = end(b, b0);
  }

  /// Makes what is light and soft in colour, as most skin is in anime, softer
  /// and creamier, or warmer. Brown skin keeps its own shade, and clothes and
  /// fire, which are stronger in colour, stay.
  (double, double, double) _fair(double r, double g, double b) {
    final top = math.max(r, math.max(g, b));
    final low = math.min(r, math.min(g, b));
    final span = top - low;
    if (span < 0.01 || r < g || r < b) return (r, g, b);
    final strong = span / top;
    // From rose, at a little below nothing, over orange to yellow.
    final hue = 60 * (g - b) / span;
    final weight = _step(-22, 6, hue) *
        (1 - _step(40, 58, hue)) *
        _step(0.03, 0.13, strong) *
        (1 - _step(0.46, 0.66, strong)) *
        _step(0.62, 0.9, top);
    if (weight <= 0) return (r, g, b);
    final by = _skin * weight;
    final light = _luma(r, g, b);
    // Towards the hue of cream.
    final g1 = g + (low + span * 0.56 - g) * 0.45 * by.abs();
    final aim = light + (by > 0 ? (1 - light) * 0.3 : light * 0.14) * by;
    final keep = aim / math.max(_luma(r, g1, b), 0.0001);
    final less = 1 - (by > 0 ? 0.36 : 0.3) * by;
    double end(double c) => aim + (c * keep - aim) * less;
    return (end(r), end(g1), end(b));
  }

  static final _hues = [for (final band in ColourBand.values) band.hue, 360.0];

  /// Changes each colour by the two bands that it lies between.
  (double, double, double) _mixed(double r, double g, double b) {
    final top = math.max(r, math.max(g, b));
    final low = math.min(r, math.min(g, b));
    final span = top - low;
    if (span < 0.004 || top <= 0) return (r, g, b);
    var hue = top == r
        ? (g - b) / span
        : top == g
            ? 2 + (b - r) / span
            : 4 + (r - g) / span;
    hue = (hue * 60) % 360;
    var i = 0;
    while (hue >= _hues[i + 1]) {
      i++;
    }
    final next = _step(_hues[i], _hues[i + 1], hue);
    const n = BandControl.values;
    double at(BandControl control) {
      final bands = _grade._bands;
      final a = bands[i * n.length + control.index];
      final c = bands[(i + 1) % ColourBand.values.length * n.length +
          control.index];
      return (a + (c - a) * next) / ColourGrade.range;
    }

    // Grey has no colour of its own to be changed.
    final weight = _step(0, 0.18, span / top);
    final light = _luma(r, g, b);
    final turned = (hue + 32 * at(BandControl.hue) * weight) % 360 / 60;
    double of(double from) {
      final k = (from + turned) % 6;
      return top - span * (math.min(k, 4 - k).clamp(0.0, 1.0));
    }

    var r1 = of(5), g1 = of(3), b1 = of(1);
    final t = _luma(r1, g1, b1);
    // Another colour as bright as the one before, unless it is asked for.
    final aim = light * (1 + 0.45 * at(BandControl.light) * weight);
    final keep = aim / math.max(t, 0.0001);
    final more = at(BandControl.saturation) * weight;
    final by = 1 + (more > 0 ? 0.9 * more : more);
    r1 = aim + (r1 * keep - aim) * by;
    g1 = aim + (g1 * keep - aim) * by;
    b1 = aim + (b1 * keep - aim) * by;
    return (r1, g1, b1);
  }
}
