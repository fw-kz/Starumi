import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/pages/player/controller/player_models.dart';

void main() {
  test('nothing that a server is told can be read in the log of the player',
      () {
    // What mpv and media_kit really write.
    expect(
      withoutAddresses('PlayerLog(prefix: cplayer, level: info, text: Playing: '
          'http://192.168.1.20:8096/Videos/1/stream?api_key=secret)'),
      'PlayerLog(prefix: cplayer, level: info, text: Playing: 192.168.1.20)',
    );
    expect(
      withoutAddresses('Failed to open https://media.example/a%20b.mkv?t=1.'),
      'Failed to open media.example',
    );
    for (final line in [
      'Set property: http-header-fields=["Authorization: MediaBrowser x"]',
      'Playlist(medias: [Media(https://media.example/1, extras: null, '
          'httpHeaders: {Authorization: MediaBrowser x}, start: null, '
          'end: null)], index: 0)',
      'request: GET / HTTP/1.1\nCookie: a=b',
    ]) {
      expect(withoutAddresses(line), isNull, reason: line);
    }
    expect(withoutAddresses('Video: h264 1920x1080 23.976fps'),
        'Video: h264 1920x1080 23.976fps');
  });
}
