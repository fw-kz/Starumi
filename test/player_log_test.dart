import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/pages/player/controller/player_models.dart';
import 'package:kazumi/services/player/player_error_mapper.dart';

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

  test('a server that goes quiet is not taken for a wrong link', () {
    String? why(String said, {bool isFile = false, bool isFromServer = false}) =>
        PlayerErrorMapper.whyNotOpened(said,
            isFile: isFile, isFromServer: isFromServer);

    // The player says this of a page that isn't a video, and also when a server
    // stops halfway through the beginning of one.
    const unknown = 'Failed to recognize file format.';
    expect(why(unknown), 'This link doesn\'t lead to a video');
    expect(why(unknown, isFromServer: true),
        'The server didn\'t send the video. Try again');
    expect(why(unknown, isFile: true),
        'This file isn\'t a video Starumi can play');

    const closed = 'Failed to open https://media.example/1.';
    expect(why(closed), contains('The link didn\'t answer'));
    expect(why(closed, isFromServer: true),
        'The server stopped answering. Try again');
    expect(why(closed, isFile: true), contains('Add it again'));

    expect(why('Could not open codec.', isFromServer: true), isNull);
  });
}
