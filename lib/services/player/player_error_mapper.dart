class PlayerErrorMapper {
  const PlayerErrorMapper._();

  /// What the player's words mean for a video it couldn't open. Null for
  /// everything else it complains about.
  static String? whyNotOpened(Object error, {required bool isFile}) {
    final message = '$error';
    if (message.contains('Failed to recognize file format')) {
      return isFile
          ? 'This file isn\'t a video Starumi can play'
          : 'This link doesn\'t lead to a video';
    }
    if (message.contains('Failed to open')) {
      return isFile
          ? 'The file couldn\'t be opened. Add it again'
          : 'The link didn\'t answer. Check that it still works';
    }
    return null;
  }
}
