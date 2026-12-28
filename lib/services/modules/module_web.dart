import 'dart:convert';
import 'dart:typed_data';

/// What the script of a module asks a site for.
class ModuleRequest {
  const ModuleRequest(
    this.address, {
    this.method = 'GET',
    this.headers = const {},
    this.body,
    this.isJson = false,
    this.follows = true,
  });

  final Uri address;
  final String method;
  final Map<String, String> headers;
  final String? body;

  /// Whether [body] was put into words as JSON on the way.
  final bool isJson;

  /// Whether to go where the site leads, or to say that it leads somewhere.
  final bool follows;
}

/// What came back, whatever its status is.
class ModuleAnswer {
  const ModuleAnswer({
    required this.status,
    required this.address,
    required this.headers,
    required this.bytes,
  });

  final int status;

  /// Where it came from in the end.
  final Uri address;
  final Map<String, String> headers;
  final Uint8List bytes;

  static final _charset =
      RegExp(r'charset\s*=\s*"?([\w-]+)', caseSensitive: false);

  /// The body as text, in the [encoding] that is asked for, or the one the site
  /// names, or UTF-8.
  String text({String? encoding}) {
    final named = encoding ??
        _charset
            .firstMatch(headers['Content-Type'] ?? '')
            ?.group(1);
    return switch (named?.toLowerCase()) {
      'iso-8859-1' || 'latin1' || 'ascii' || 'us-ascii' || 'windows-1252' ||
      'cp1252' =>
        _read(_western),
      'windows-1251' || 'cp1251' => _read(_cyrillic),
      'utf-16' || 'utf16' || 'utf-16le' => String.fromCharCodes(
          [for (var i = 0; i + 1 < bytes.length; i += 2) bytes[i] | bytes[i + 1] << 8]),
      _ => utf8.decode(bytes, allowMalformed: true),
    };
  }

  /// [upper] has the letters that come at the end of the 256.
  String _read(String upper) {
    final first = 256 - upper.length;
    return String.fromCharCodes([
      for (final byte in bytes)
        byte < first ? byte : upper.codeUnitAt(byte - first),
    ]);
  }

  static final _western = '€\u0081‚ƒ„…†‡ˆ‰Š‹Œ\u008dŽ\u008f'
      '\u0090‘’“”•–—˜™š›œ\u009džŸ'
      '${String.fromCharCodes([for (var i = 0xa0; i < 0x100; i++) i])}';

  static const _cyrillic = 'ЂЃ‚ѓ„…†‡€‰Љ‹ЊЌЋЏ'
      'ђ‘’“”•–—\u0098™љ›њќћџ'
      '\u00a0ЎўЈ¤Ґ¦§Ё©Є«¬\u00ad®Ї'
      '°±Ііґµ¶·ё№є»јЅѕї'
      'АБВГДЕЖЗИЙКЛМНОП'
      'РСТУФХЦЧШЩЪЫЬЭЮЯ'
      'абвгдежзийклмноп'
      'рстуфхцчшщъыьэюя';
}
