import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/utils/episode_number.dart';

void main() {
  const names = {
    '[Group] Sousou no Frieren - 05 (1080p) [ABCD1234].mkv': 5,
    '[Group] Show - 05v2 [720p].mkv': 5,
    '[Group][Show][05][1080p][HEVC].mkv': 5,
    'Frieren.S01E05.1080p.WEB-DL.AAC2.0.x265.mkv': 5,
    'Show S02E13 The One With 3 Names.mkv': 13,
    'Show 1x05.avi': 5,
    'Show 1920x1080 07.mkv': 7,
    'Show Episode 12.mp4': 12,
    'Attack on Titan Season 2 Episode 3.mkv': 3,
    'EP07.mp4': 7,
    'Show e7.mp4': 7,
    'Show #11.mp4': 11,
    '第05話.mp4': 5,
    'Show 第12集 1080p.mp4': 12,
    '05.mkv': 5,
    '5.mp4': 5,
    'Mob Psycho 100 - 03.mkv': 3,
    'Mob Psycho 100 III - 03 [1080p][HEVC 10bit].mkv': 3,
    '86 - Eighty Six - 09.mkv': 9,
    'Show_05_[720p].mkv': 5,
    'Show S2 - 05.mkv': 5,
    'Show.Name.05.1080p.mkv': 5,
    'Show (2023) 05.mkv': 5,
    'Show 2023 05.mkv': 5,
    'Show 2nd Season - 04.mkv': 4,
    'One Piece - 1071 [1080p].mkv': 1071,
    'One Piece 1071.mkv': 1071,
  };
  for (final MapEntry(key: name, value: number) in names.entries) {
    test(name, () => expect(episodeNumberIn(name), number));
  }

  for (final name in [
    'Your Name (2016) [1080p].mkv',
    'Your Name 2016 1080p BluRay x264 AAC 5.1.mkv',
    'A Silent Voice.mp4',
    'Attack on Titan Season 3.mkv',
    'Show S2.mkv',
    'Show - 12.5 [1080p].mkv',
    'Show - 00.mkv',
    'RPReplay_Final1700000000.MP4',
  ]) {
    test('$name names no episode',
        () => expect(episodeNumberIn(name), isNull));
  }

  test('files without a number get the next free one', () {
    expect(
      episodeNumbersFor(['Show - 02.mkv', 'Extra.mkv', 'Show - 01.mkv', 'b.mkv']),
      [2, 3, 1, 4],
    );
    expect(episodeNumbersFor(['a.mkv', 'b.mkv'], first: 7), [7, 8]);
    expect(episodeNumbersFor(['Show - 05.mkv', 'Show - 05v2.mkv']), [5, 5]);
  });

  test('a season that counts on from the one before starts over', () {
    expect(
      episodeNumbersFor(['Show - 25.mkv', 'Show - 26.mkv', 'Extra.mkv'],
          total: 12),
      [1, 2, 3],
    );
    expect(
      episodeNumbersFor(['Show - 29.mkv', 'Show - 30.mkv'],
          first: 5, total: 12),
      [5, 6],
    );
    expect(episodeNumbersFor(['Show - 11.mkv', 'Show - 12.mkv'], total: 12),
        [11, 12]);
    expect(episodeNumbersFor(['Show - 25.mkv']), [25]);
  });
}
