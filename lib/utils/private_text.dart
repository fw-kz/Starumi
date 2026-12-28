/// What may be seen of [text], something that the player says about a private
/// video, or the script of a module about anything. Of addresses that is only
/// the server, and nothing at all of what is sent to it.
String? withoutAddresses(String text) => _sent.hasMatch(text)
    ? null
    : text.replaceAllMapped(_address,
        (match) => Uri.tryParse(match[0]!)?.host ?? '');

final _sent = RegExp('http-?header|authorization|cookie|token',
    caseSensitive: false);
final _address = RegExp(r'''https?://[^\s'"\]),]+''');
