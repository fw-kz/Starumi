import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/player/track_names.dart';

void main() {
  TrackFacts track(String id, {String? title, String? language, int? channels}) =>
      (id: id, title: title, language: language, channels: channels);

  List<(String, String?)> shown(List<TrackFacts> tracks) =>
      [for (final track in nameTracks(tracks)) (track.name, track.detail)];

  test('a track is called by its language', () {
    expect(
      shown([
        track('1', language: 'jpn', channels: 2),
        track('2', language: 'en', title: 'Commentary', channels: 6),
        track('3', language: 'pt-BR'),
        track('4', language: 'ger', title: 'German'),
      ]),
      [
        ('Japanese', 'Stereo'),
        ('English', 'Commentary  ·  5.1'),
        ('Portuguese (Brazil)', null),
        ('German', null),
      ],
    );
  });

  test('a track without a language is called by its title or its place', () {
    expect(
      shown([
        track('1', title: 'Signs'),
        track('2', language: 'und'),
        track('3'),
      ]),
      [('Signs', null), ('Track 2', null), ('Track 3', null)],
    );
  });

  test('subtitles in a file of their own say which file it is', () {
    expect(
      shown([
        track('1', title: 'Show - 05.en.srt', language: 'en'),
        track('2', title: 'Show - 05.ass'),
        track('3', title: 'Show - 05.de.srt'),
      ]),
      [
        ('English', 'Show - 05.en'),
        ('Subtitle file', 'Show - 05'),
        ('German', 'Show - 05.de'),
      ],
    );
  });

  test('a language is the same however it is written', () {
    final tracks = nameTracks([
      track('1', language: 'ger'),
      track('2', language: 'en', title: 'Signs'),
      track('3', language: 'eng'),
      track('4', title: 'Something'),
    ]);
    expect(inLanguage(tracks, ['eng'])?.id, '2');
    expect(inLanguage(tracks, ['fr', 'de'])?.id, '1');
    expect(inLanguage(tracks, ['en-GB', 'de'])?.id, '2');
    expect(inLanguage(tracks, ['', 'fr']), isNull);
  });

  group('what was chosen', () {
    final tracks = nameTracks([
      track('1', language: 'eng', title: 'Full subtitles'),
      track('2', language: 'eng', title: 'Signs & songs'),
    ]);

    test('is found again in the next video', () {
      final wish = TrackWish.decode(tracks[1].wish.encode());
      expect(wish.among(tracks)?.id, '2');
      // Left to the player, which goes by the language.
      expect(wish.among(nameTracks([track('1', language: 'eng')])), isNull);
      expect(wish.language, 'eng');
    });

    test('is found again in a file with another name', () {
      final before = nameTracks(
          [track('1', language: 'en', title: 'Show - 05.en.srt')]);
      final next = nameTracks(
          [track('1', language: 'en', title: 'Show - 06.en.srt')]);
      expect(TrackWish.decode(before.single.wish.encode()).among(next)?.id,
          '1');
    });

    test('can be none', () {
      final off = TrackWish.decode(const TrackWish.off().encode());
      expect(off.isOff, isTrue);
      expect(off.among(tracks), isNull);
      expect(TrackWish.decode(''), const TrackWish());
      expect(const TrackWish().among(nameTracks([track('1')])), isNull);
    });
  });
}
