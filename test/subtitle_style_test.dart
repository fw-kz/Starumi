import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/player/subtitle_style.dart';
import 'package:kazumi/services/video_link.dart';

void main() {
  test('a style comes back as it was kept', () {
    const style = SubtitleStyle(
      size: 140,
      height: 12,
      isBold: false,
      colour: Color(0xFFFFE14D),
      outline: 3.5,
      shadow: 4,
      softness: 2.5,
      shadowStrength: 40,
      shadowColour: Color(0xFF6FB8FF),
      hasBox: true,
      changesStyled: false,
      movesUp: false,
    );
    expect(SubtitleStyle.decode(style.encode()), style);
    for (final (style: look, name: _) in SubtitleStyle.looks) {
      expect(SubtitleStyle.decode(look.encode()), look);
    }
  });

  test('what isn\'t one is the usual style, and nothing goes too far', () {
    for (final text in ['', 'x', '[]', '{}', '{"size":"big"}']) {
      expect(SubtitleStyle.decode(text), const SubtitleStyle(), reason: text);
    }
    final far = SubtitleStyle.decode(
        '{"size":9000,"height":-5,"outline":99,"colour":0}');
    expect((far.size, far.height, far.outline), (200, 0, 8.0));
    expect(far.colour, SubtitleStyle.black);
  });

  test('a style of their own only goes once another is asked for', () {
    String of(SubtitleStyle style) => style.properties['sub-ass-override']!;
    expect(of(const SubtitleStyle()), 'scale');
    expect(of(const SubtitleStyle(size: 150, height: 10)), 'scale');
    expect(of(const SubtitleStyle(shadow: 4)), 'force');
    expect(of(const SubtitleStyle(shadow: 4, changesStyled: false)), 'scale');
  });

  test('the colours are written as mpv reads them', () {
    final said = const SubtitleStyle(
            colour: Color(0xFFFFE14D), shadowStrength: 50)
        .properties;
    expect(said['sub-color'], '#FFFFE14D');
    expect(said['sub-back-color'], '#80000000');
  });

  test('the link of a module isn\'t taken for a video', () {
    LinkCheck of(String type, String address) =>
        VideoLink.kindOf(type, Uri.parse(address));
    expect(of('text/plain', 'https://a.example/m/site.json'), LinkCheck.module);
    expect(of('application/json', 'https://a.example/m'), LinkCheck.module);
    expect(of('text/html; charset=utf-8', 'https://a.example/watch/1'),
        LinkCheck.webPage);
    expect(of('image/png', 'https://a.example/1'), LinkCheck.notVideo);
    for (final type in ['video/mp4', 'application/octet-stream', '',
        'application/vnd.apple.mpegurl', 'text/plain']) {
      expect(of(type, 'https://a.example/1'), LinkCheck.fine, reason: type);
    }
  });
}
