import 'dart:math' as math;

import 'package:path/path.dart' as path;

/// What brackets hold is mostly about the release: its group, size, checksum.
final _brackets = RegExp(r'\[[^\]]*\]|\([^)]*\)|\{[^}]*\}|【[^】]*】');

/// An episode on its own in brackets, as in "[Show][05][1080p]". Not a year.
final _inBrackets =
    RegExp(r'[\[【](?!(?:19|20)\d{2}\D)(\d{1,4})(?:v\d)?[\]】]');

/// What names an episode as one, the clearest way first.
final _named = [
  RegExp(r'(?<![a-z0-9])s\d{1,2}[\s._-]*e(\d{1,4})(?!\d)', caseSensitive: false),
  RegExp(r'(?<![a-z0-9])\d{1,2}x(\d{2,4})(?!\d)', caseSensitive: false),
  RegExp(
    r'(?<![a-z])(?:episode|ep|e)[\s._-]*(\d{1,4})(?!\d)',
    caseSensitive: false,
  ),
  RegExp(r'第\s*(\d{1,4})\s*[话話集回]'),
  RegExp(r'#\s*(\d{1,4})(?!\d)'),
];

/// " - 05", the last one if there are several.
final _dashed =
    RegExp(r'\s[-–—]\s*(\d{1,4})(?:v\d)?(?=\s|$)', caseSensitive: false);

/// Numbers that are about the picture, the sound or the season.
final _other = RegExp(
  r'(?<![a-z0-9])(?:'
  r'\d{3,4}[pi]|\d{3,4}x\d{3,4}|[248]k|\d{2,3}fps|(?:8|10|12)-?bit|'
  r'[xh][\s.]?26[45]|av1|mp[34]|(?:aac|ac3|eac3|ddp?|dts|flac|opus)?[\s.]?[1257]\.[01]|'
  r'(?:season|part|cour|vol|volume|s)[\s._]*\d{1,2}|\d{1,2}(?:st|nd|rd|th)|'
  r'(?:19|20)\d{2}|\d+\.5'
  r')(?![a-z0-9])',
  caseSensitive: false,
);

final _alone = RegExp(r'(?<![a-z0-9])(\d{1,4})(?:v\d)?(?![a-z0-9])',
    caseSensitive: false);

/// The episode the name of a video file speaks of, null when it names none.
int? episodeNumberIn(String fileName) {
  final name = path.basenameWithoutExtension(fileName);
  final title = name.replaceAll(_brackets, ' ').replaceAll('_', ' ');
  for (final pattern in _named) {
    if (pattern.firstMatch(title) case final match?) return _read(match);
  }
  final plain = title.replaceAll(_other, ' ');
  if (_dashed.allMatches(plain).lastOrNull case final match?) {
    return _read(match);
  }
  if (_inBrackets.allMatches(name).lastOrNull case final match?) {
    return _read(match);
  }
  if (_alone.allMatches(plain).lastOrNull case final match?) {
    return _read(match);
  }
  return null;
}

int? _read(RegExpMatch match) {
  final number = int.parse(match.group(1)!);
  return number == 0 ? null : number;
}

/// An episode for each of [names]: the one it speaks of, or the next one from
/// [first] on that no other name has. Null stands for a name that says nothing.
///
/// Files of a later season often count on from the season before. When they go
/// past [total], the first of them becomes [first].
List<int> episodeNumbersFor(
  List<String?> names, {
  int first = 1,
  int? total,
}) {
  final numbers = [
    for (final name in names) name == null ? null : episodeNumberIn(name),
  ];
  final found = numbers.nonNulls;
  final past = total != null && found.any((number) => number > total);
  final shift = past ? first - found.reduce(math.min) : 0;
  final taken = {for (final number in found) number + shift};
  var next = first;
  return [
    for (final number in numbers)
      if (number != null)
        number + shift
      else
        () {
          while (!taken.add(next)) {
            next++;
          }
          return next;
        }(),
  ];
}
