class PlayerErrorMapper {
  const PlayerErrorMapper._();

  static const wentQuiet = 'The server stopped answering. Try again';

  /// What the player's words mean for a video it couldn't open. Null for
  /// everything else it complains about.
  ///
  /// It says the same about a server that goes quiet halfway as about a page
  /// that isn't a video. [isFromServer] tells them apart: a module has asked its
  /// server for the video just before.
  static String? whyNotOpened(
    Object error, {
    required bool isFile,
    required bool isFromServer,
  }) {
    final message = '$error';
    if (message.contains('Failed to recognize file format')) {
      if (isFile) return 'This file isn\'t a video Starumi can play';
      return isFromServer
          ? 'The server didn\'t send the video. Try again'
          : 'This link doesn\'t lead to a video';
    }
    if (message.contains('Failed to open')) {
      if (isFile) return 'The file couldn\'t be opened. Add it again';
      return isFromServer
          ? wentQuiet
          : 'The link didn\'t answer. Check that it still works';
    }
    return null;
  }
}
