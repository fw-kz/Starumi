/// A sound track or subtitles, the way a list names them.
class NamedTrack {
  const NamedTrack({
    required this.id,
    required this.name,
    this.detail,
    this.language = '',
    this.title = '',
  });

  /// mpv's number for it.
  final String id;

  /// The language, if the file says which it is.
  final String name;

  /// What else the file says about it.
  final String? detail;
  final String language;
  final String title;

  TrackWish get wish => TrackWish(language: language, title: title);
}

/// A choice that is kept for the videos to come.
class TrackWish {
  const TrackWish({this.language = '', this.title = ''}) : isOff = false;
  const TrackWish.off()
      : language = '',
        title = '',
        isOff = true;

  final String language;
  final String title;
  final bool isOff;

  bool get isNone => !isOff && language.isEmpty && title.isEmpty;

  static const _off = 'off';

  /// A language never has a space in it.
  String encode() => isOff ? _off : isNone ? '' : '$language $title';

  static TrackWish decode(String text) {
    if (text == _off) return const TrackWish.off();
    final end = text.indexOf(' ');
    if (end < 0) return const TrackWish();
    return TrackWish(
      language: text.substring(0, end),
      title: text.substring(end + 1),
    );
  }

  /// The track of [tracks] that is just like the one chosen before. mpv only
  /// goes by the language, and a file often has two in the same one.
  NamedTrack? among(List<NamedTrack> tracks) {
    if (isOff || isNone) return null;
    for (final track in tracks) {
      if (track.language == language && track.title == title) return track;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is TrackWish &&
      other.isOff == isOff &&
      other.language == language &&
      other.title == title;

  @override
  int get hashCode => Object.hash(isOff, language, title);
}

/// What a file says about one of its tracks.
typedef TrackFacts = ({
  String id,
  String? title,
  String? language,
  int? channels,
});

List<NamedTrack> nameTracks(Iterable<TrackFacts> tracks) {
  final named = <NamedTrack>[];
  for (final (i, track) in tracks.indexed) {
    final title = track.title?.trim() ?? '';
    // Subtitles in a file of their own have its name for a title, which is
    // another one for every episode.
    final file = _subtitleFile.firstMatch(title)?[1];
    // "Show - 05.en" says what nobody else may have said.
    final code = languageName(track.language) == null && file != null
        ? file.split('.').last
        : track.language;
    final language = languageName(code);
    if (file != null) {
      named.add(NamedTrack(
        id: track.id,
        name: language ?? 'Subtitle file',
        detail: file,
        language: language == null ? '' : code!,
      ));
      continue;
    }
    final channels = switch (track.channels) {
      1 => 'Mono',
      2 => 'Stereo',
      6 => '5.1',
      8 => '7.1',
      _ => null,
    };
    final name = language ?? (title.isEmpty ? 'Track ${i + 1}' : title);
    final more = [
      if (title.isNotEmpty && title.toLowerCase() != name.toLowerCase()) title,
      ?channels,
    ];
    named.add(NamedTrack(
      id: track.id,
      name: name,
      detail: more.isEmpty ? null : more.join('  ·  '),
      language: track.language ?? '',
      title: title,
    ));
  }
  return named;
}

final _subtitleFile =
    RegExp(r'^(.+)\.(srt|ass|ssa|vtt)$', caseSensitive: false);

/// The first of [tracks] in one of the [wanted] languages, the first of which
/// counts most. A server writes `en` for what a file calls `eng`.
NamedTrack? inLanguage(List<NamedTrack> tracks, Iterable<String> wanted) {
  String? plain(String code) => languageName(code.split(RegExp('[-_]')).first);
  for (final name in wanted.map(plain).nonNulls) {
    for (final track in tracks) {
      if (plain(track.language) == name) return track;
    }
  }
  return null;
}

/// The English name of a language written as `en`, `eng` or `en-GB`. Null for
/// one that isn't known or isn't said.
String? languageName(String? code) {
  if (code == null) return null;
  final parts = code.split(RegExp('[-_]'));
  final name = _languages[parts.first.toLowerCase()];
  if (name == null) return null;
  final region =
      parts.length > 1 ? _regions[parts.last.toLowerCase()] : null;
  return region == null ? name : '$name ($region)';
}

const _regions = {
  '419': 'Latin America',
  'br': 'Brazil',
  'ca': 'Canada',
  'cn': 'Simplified',
  'es': 'Spain',
  'gb': 'UK',
  'hans': 'Simplified',
  'hant': 'Traditional',
  'hk': 'Hong Kong',
  'mx': 'Mexico',
  'pt': 'Portugal',
  'tw': 'Traditional',
  'us': 'US',
};

final _languages = {
  for (final MapEntry(:key, :value) in _names.entries)
    for (final code in key.split(' ')) code: value,
};

const _names = {
  'ar ara': 'Arabic',
  'bg bul': 'Bulgarian',
  'bn ben': 'Bengali',
  'ca cat': 'Catalan',
  'cs ces cze': 'Czech',
  'da dan': 'Danish',
  'de deu ger': 'German',
  'el ell gre': 'Greek',
  'en eng': 'English',
  'es spa': 'Spanish',
  'et est': 'Estonian',
  'eu eus baq': 'Basque',
  'fa fas per': 'Persian',
  'fi fin': 'Finnish',
  'fil tl tgl': 'Filipino',
  'fr fra fre': 'French',
  'gl glg': 'Galician',
  'he heb': 'Hebrew',
  'hi hin': 'Hindi',
  'hr hrv': 'Croatian',
  'hu hun': 'Hungarian',
  'id ind': 'Indonesian',
  'is isl ice': 'Icelandic',
  'it ita': 'Italian',
  'ja jpn': 'Japanese',
  'ko kor': 'Korean',
  'la lat': 'Latin',
  'lt lit': 'Lithuanian',
  'lv lav': 'Latvian',
  'ms msa may': 'Malay',
  'nl nld dut': 'Dutch',
  'no nb nor nob nn nno': 'Norwegian',
  'pl pol': 'Polish',
  'pt por': 'Portuguese',
  'ro ron rum': 'Romanian',
  'ru rus': 'Russian',
  'sk slk slo': 'Slovak',
  'sl slv': 'Slovenian',
  'sr srp': 'Serbian',
  'sv swe': 'Swedish',
  'ta tam': 'Tamil',
  'te tel': 'Telugu',
  'th tha': 'Thai',
  'tr tur': 'Turkish',
  'uk ukr': 'Ukrainian',
  'vi vie': 'Vietnamese',
  'zh zho chi': 'Chinese',
};
