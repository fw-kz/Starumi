import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/player/skip_times.dart';

void main() {
  const length = Duration(minutes: 24);
  Duration s(int seconds) => Duration(seconds: seconds);

  test('chapters say where the opening and the ending are', () {
    expect(
      SkipTimes.fromChapters([
        (title: 'Prologue', start: s(0)),
        (title: 'Opening', start: s(60)),
        (title: 'Part A', start: s(150)),
        (title: 'Endless Night', start: s(700)),
        (title: 'ED', start: s(1300)),
        (title: 'Preview', start: s(1390)),
      ], length),
      [
        SkipPart(SkipKind.opening, s(60), s(150)),
        SkipPart(SkipKind.ending, s(1300), s(1390)),
      ],
    );
  });

  test('a chapter that is far too long or short isn\'t one', () {
    expect(
      SkipTimes.fromChapters([
        (title: 'Intro', start: s(0)),
        (title: 'OP', start: s(600)),
        (title: 'Chapter 3', start: s(604)),
      ], length),
      isEmpty,
    );
  });

  test('the answer of AniSkip is read', () {
    Map<String, Object> part(String type, num start, num end) => {
          'interval': {'startTime': start, 'endTime': end},
          'skipType': type,
          'skipId': 'x',
          'episodeLength': 1440,
        };
    expect(
      SkipTimes.read({
        'found': true,
        'results': [
          part('ed', 1321.01, 1401.16),
          part('mixed-op', 90, 180.5),
          part('op', 91, 181),
          part('other', 1, 90),
          part('recap', 1500, 1600),
        ],
      }, length),
      [
        SkipPart(SkipKind.ending, const Duration(milliseconds: 1321010),
            const Duration(milliseconds: 1401160)),
        SkipPart(SkipKind.opening, s(90), const Duration(milliseconds: 180500)),
      ],
    );
    expect(SkipTimes.read(null, length), isEmpty);
    expect(SkipTimes.read({'results': [1, {}]}, length), isEmpty);
  });

  test('the button goes shortly before the end', () {
    final part = SkipPart(SkipKind.opening, s(60), s(150));
    expect(part.holds(s(59)), isFalse);
    expect(part.holds(s(60)), isTrue);
    expect(part.holds(s(148)), isFalse);
  });
}
