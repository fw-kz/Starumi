import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// How subtitles look. The sizes are for a picture 720 high.
@immutable
class SubtitleStyle {
  const SubtitleStyle({
    this.size = 100,
    this.height = 0,
    this.isBold = true,
    this.colour = white,
    this.outline = 2.2,
    this.outlineColour = black,
    this.shadow = 0.8,
    this.softness = 0,
    this.shadowStrength = 70,
    this.shadowColour = black,
    this.hasBox = false,
    this.boxStrength = 60,
    this.boxColour = black,
    this.changesStyled = true,
    this.movesUp = true,
  });

  static const white = Color(0xFFFFFFFF);
  static const black = Color(0xFF000000);

  /// What can be chosen for each part.
  static const colours = [
    (name: 'White', colour: white),
    (name: 'Cream', colour: Color(0xFFFFF1CF)),
    (name: 'Yellow', colour: Color(0xFFFFE14D)),
    (name: 'Orange', colour: Color(0xFFFF9F45)),
    (name: 'Pink', colour: Color(0xFFFF7FB6)),
    (name: 'Purple', colour: Color(0xFFB79BFF)),
    (name: 'Blue', colour: Color(0xFF6FB8FF)),
    (name: 'Green', colour: Color(0xFF7BE58A)),
    (name: 'Grey', colour: Color(0xFF8A8F98)),
    (name: 'Black', colour: black),
  ];

  static const looks = [
    (name: 'Classic', style: SubtitleStyle()),
    (
      name: 'Shadow',
      style: SubtitleStyle(outline: 0.6, shadow: 3, shadowStrength: 90),
    ),
    (
      name: 'Soft',
      style: SubtitleStyle(
        outline: 1.8,
        shadow: 1.5,
        softness: 4,
        shadowStrength: 90,
      ),
    ),
    (
      name: 'Glow',
      style: SubtitleStyle(
        outline: 3,
        outlineColour: Color(0xFFB79BFF),
        shadow: 0,
        softness: 7,
      ),
    ),
    (name: 'Yellow', style: SubtitleStyle(colour: Color(0xFFFFE14D))),
    (name: 'Box', style: SubtitleStyle(hasBox: true, isBold: false)),
  ];

  /// In percent.
  final int size;

  /// How far they stand above their usual place, in percent of the picture.
  final int height;
  final bool isBold;
  final Color colour;
  final double outline;
  final Color outlineColour;

  /// How far the shadow falls, and how strong it is in percent.
  final double shadow;
  final double softness;
  final int shadowStrength;
  final Color shadowColour;

  /// A box behind the words takes the place of the outline and the shadow.
  final bool hasBox;
  final int boxStrength;
  final Color boxColour;

  /// Whether subtitles with a style of their own get this one.
  final bool changesStyled;

  /// Whether they make room for the controls.
  final bool movesUp;

  static const maxHeight = 60;
  static const maxOutline = 8.0;
  static const maxShadow = 10.0;
  static const maxSoftness = 12.0;

  SubtitleStyle copyWith({
    int? size,
    int? height,
    bool? isBold,
    Color? colour,
    double? outline,
    Color? outlineColour,
    double? shadow,
    double? softness,
    int? shadowStrength,
    Color? shadowColour,
    bool? hasBox,
    int? boxStrength,
    Color? boxColour,
    bool? changesStyled,
    bool? movesUp,
  }) => SubtitleStyle(
    size: size ?? this.size,
    height: height ?? this.height,
    isBold: isBold ?? this.isBold,
    colour: colour ?? this.colour,
    outline: outline ?? this.outline,
    outlineColour: outlineColour ?? this.outlineColour,
    shadow: shadow ?? this.shadow,
    softness: softness ?? this.softness,
    shadowStrength: shadowStrength ?? this.shadowStrength,
    shadowColour: shadowColour ?? this.shadowColour,
    hasBox: hasBox ?? this.hasBox,
    boxStrength: boxStrength ?? this.boxStrength,
    boxColour: boxColour ?? this.boxColour,
    changesStyled: changesStyled ?? this.changesStyled,
    movesUp: movesUp ?? this.movesUp,
  );

  /// [look] with the size and the place of this one.
  SubtitleStyle dressedAs(SubtitleStyle look) => look.copyWith(
    size: size,
    height: height,
    changesStyled: changesStyled,
    movesUp: movesUp,
  );

  bool looksLike(SubtitleStyle other) => dressedAs(other) == this;

  /// Whether the words themselves are as they come.
  bool get isPlain => looksLike(const SubtitleStyle());

  /// The same in the words of mpv.
  Map<String, String> get properties => {
    'sub-scale': (size / 100).toStringAsFixed(2),
    'sub-bold': isBold ? 'yes' : 'no',
    'sub-color': _hex(colour),
    'sub-border-style': hasBox ? 'background-box' : 'outline-and-shadow',
    'sub-outline-size': hasBox ? '0' : outline.toStringAsFixed(1),
    'sub-outline-color': _hex(outlineColour),
    // For a box this is how far it reaches around the words.
    'sub-shadow-offset': hasBox ? '6' : shadow.toStringAsFixed(1),
    'sub-back-color': hasBox
        ? _hex(boxColour, boxStrength)
        : _hex(shadowColour, shadowStrength),
    'sub-blur': hasBox ? '0' : softness.toStringAsFixed(1),
    // Those with a style of their own keep it until someone asks for
    // another. Signs have a place of their own and always do.
    'sub-ass-override': changesStyled && !isPlain ? 'force' : 'scale',
  };

  static String _hex(Color colour, [int percent = 100]) {
    String two(num value) =>
        value.round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    return '#${two(percent * 255 / 100)}${two(colour.r * 255)}'
            '${two(colour.g * 255)}${two(colour.b * 255)}'
        .toUpperCase();
  }

  String encode() => jsonEncode({
    'size': size,
    'height': height,
    'bold': isBold,
    'colour': colour.toARGB32(),
    'outline': outline,
    'outlineColour': outlineColour.toARGB32(),
    'shadow': shadow,
    'softness': softness,
    'shadowStrength': shadowStrength,
    'shadowColour': shadowColour.toARGB32(),
    'box': hasBox,
    'boxStrength': boxStrength,
    'boxColour': boxColour.toARGB32(),
    'styled': changesStyled,
    'movesUp': movesUp,
  });

  static SubtitleStyle decode(String text) {
    const usual = SubtitleStyle();
    final Object? json;
    try {
      json = text.isEmpty ? null : jsonDecode(text);
    } on FormatException {
      return usual;
    }
    if (json is! Map) return usual;
    final map = json;
    num number(String key, num otherwise, num least, num most) =>
        switch (map[key]) {
          final num value when value.isFinite => value.clamp(least, most),
          _ => otherwise,
        };
    bool flag(String key, bool otherwise) =>
        map[key] is bool ? map[key] as bool : otherwise;
    Color shade(String key, Color otherwise) => switch (map[key]) {
      final int value => Color(value | 0xFF000000),
      _ => otherwise,
    };
    return SubtitleStyle(
      size: number('size', usual.size, 50, 200).round(),
      height: number('height', usual.height, 0, maxHeight).round(),
      isBold: flag('bold', usual.isBold),
      colour: shade('colour', usual.colour),
      outline: number('outline', usual.outline, 0, maxOutline).toDouble(),
      outlineColour: shade('outlineColour', usual.outlineColour),
      shadow: number('shadow', usual.shadow, 0, maxShadow).toDouble(),
      softness: number('softness', usual.softness, 0, maxSoftness).toDouble(),
      shadowStrength: number(
        'shadowStrength',
        usual.shadowStrength,
        0,
        100,
      ).round(),
      shadowColour: shade('shadowColour', usual.shadowColour),
      hasBox: flag('box', usual.hasBox),
      boxStrength: number('boxStrength', usual.boxStrength, 0, 100).round(),
      boxColour: shade('boxColour', usual.boxColour),
      changesStyled: flag('styled', usual.changesStyled),
      movesUp: flag('movesUp', usual.movesUp),
    );
  }

  List<Object> get _all => [
    size, height, isBold, colour, outline, outlineColour, shadow, softness,
    shadowStrength, shadowColour, hasBox, boxStrength, boxColour,
    changesStyled, movesUp, //
  ];

  @override
  bool operator ==(Object other) {
    if (other is! SubtitleStyle) return false;
    final mine = _all, others = other._all;
    for (var i = 0; i < mine.length; i++) {
      if (mine[i] != others[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_all);
}
