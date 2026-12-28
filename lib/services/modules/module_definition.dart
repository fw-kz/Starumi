/// What the file of a module says. The format is that of the app Sora, which
/// Shirox and others read as well: a small JSON file that leads to a script.
/// `docs/MODULES.md` explains both.
library;

/// Something in a module's file is missing or wrong.
class ModuleFormatException implements Exception {
  const ModuleFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ModuleDefinition {
  ModuleDefinition._({
    required this.json,
    required this.address,
    required this.name,
    required this.author,
    required this.version,
    required this.icon,
    required this.language,
    required this.quality,
    required this.site,
    required this.searchPage,
    required this.script,
    required this.fetchesItself,
  });

  /// [address] is where the file was, if it wasn't chosen from Files. With
  /// [hasScript] the script came along with it.
  factory ModuleDefinition.read(Object? json,
      {Uri? address, bool hasScript = false}) {
    if (json is! Map) {
      throw const ModuleFormatException('This isn\'t a module for Starumi');
    }
    // What Starumi 0.8.3 and 0.8.4 called a module.
    if (json['requests'] is Map) {
      throw const ModuleFormatException('This module was made for Starumi '
          '0.8.3 or 0.8.4, and this version reads another kind');
    }
    final name = _text(json['sourceName']);
    final script = _text(json['scriptUrl'] ?? json['scriptURL']);
    if (name.isEmpty || script.isEmpty && !hasScript) {
      throw ModuleFormatException(name.isEmpty && script.isEmpty
          ? 'This isn\'t a module for Starumi'
          : 'The file of the module has no '
              '“${name.isEmpty ? 'sourceName' : 'scriptUrl'}”');
    }
    if (_toRead.contains(_text(json['type']).toLowerCase()) ||
        json['novel'] == true) {
      throw const ModuleFormatException('This module is for reading. Starumi '
          'only plays videos');
    }
    final author = json['author'];
    return ModuleDefinition._(
      json: Map<String, dynamic>.from(json),
      address: address,
      name: name,
      author: _text(author is Map ? author['name'] : author),
      version: _text(json['version']),
      icon: _text(json['iconUrl'] ?? json['iconURL']),
      language: _text(json['language']),
      quality: _text(json['quality']),
      site: _site(_text(json['baseUrl'])),
      searchPage: _text(json['searchBaseUrl']),
      script: hasScript ? null : _resolve(address, script),
      fetchesItself: json['asyncJS'] is bool ? json['asyncJS'] as bool : null,
    );
  }

  static const _toRead = {'manga', 'mangas', 'novel', 'novels', 'book', 'books'};

  /// The file as it was read, which is what the app keeps.
  final Map<String, dynamic> json;
  final Uri? address;

  final String name;
  final String author;
  final String version;

  /// The address of a small picture.
  final String icon;
  final String language;
  final String quality;

  /// The site that the module is about.
  final Uri? site;

  /// Where the site shows what it finds, with %s in the place of the title.
  final String searchPage;

  /// Where the script is. Null when it came along with the file.
  final Uri? script;

  /// Whether the script asks the site itself. The app fetches the pages for the
  /// others. Null when the file doesn't say.
  final bool? fetchesItself;

  /// Tells it from the others. The same file is always the same module, however
  /// its name and its script change.
  String get id => address == null ? 'file $name' : '$address';

  static String _text(Object? value) => switch (value) {
        final String text => text.trim(),
        final num number => '$number',
        _ => '',
      };

  /// Often written without its beginning.
  static Uri? _site(String text) {
    if (text.isEmpty) return null;
    final address = Uri.tryParse(text.contains('://') ? text : 'https://$text');
    return address == null ||
            address.host.isEmpty ||
            !const {'http', 'https'}.contains(address.scheme)
        ? null
        : address;
  }

  static Uri _resolve(Uri? address, String script) {
    final found = Uri.tryParse(script);
    if (address == null && found != null && !found.hasScheme) {
      throw ModuleFormatException('The script of this module is another file. '
          'Choose “$script” together with it');
    }
    final whole =
        found == null || address == null ? found : address.resolveUri(found);
    if (whole == null || whole.host.isEmpty) {
      throw ModuleFormatException('“$script” isn\'t the address of a script');
    }
    return ModuleAddress.ofFile(whole);
  }
}

/// A list of modules that somebody keeps, each with the address of its file.
class ModuleRepository {
  const ModuleRepository({
    required this.address,
    required this.name,
    required this.author,
    required this.modules,
  });

  static List? _entriesOf(Object? json) => switch (json) {
        final List list => list,
        {'modules': final List list} => list,
        {'sources': final List list} => list,
        _ => null,
      };

  static bool isOne(Object? json) => _entriesOf(json) != null;

  /// Entries that can't be read are left out, so that one mistake doesn't take
  /// the others away.
  factory ModuleRepository.read(Object? json, {required Uri address}) {
    final named = json is Map ? json : const {};
    final name = ModuleDefinition._text(named['name'] ?? named['title']);
    final author = named['author'];
    final seen = <String>{};
    return ModuleRepository(
      address: address,
      name: name.isEmpty ? address.host : name,
      author: ModuleDefinition._text(author is Map ? author['name'] : author),
      modules: [
        for (final entry in _entriesOf(json) ?? const [])
          if (RepositoryEntry._read(entry, address) case final entry?
              when seen.add(entry.id))
            entry,
      ],
    );
  }

  final Uri address;
  final String name;
  final String author;
  final List<RepositoryEntry> modules;
}

class RepositoryEntry {
  const RepositoryEntry({
    required this.address,
    required this.name,
    this.description = '',
  });

  /// Some lists only have the addresses.
  static RepositoryEntry? _read(Object? json, Uri list) {
    final entry = json is Map ? json : {if (json is String) 'url': json};
    String first(List<String> names) => names
        .map((name) => ModuleDefinition._text(entry[name]))
        .firstWhere((text) => text.isNotEmpty, orElse: () => '');
    final link = Uri.tryParse(
        first(const ['url', 'manifestUrl', 'metadataUrl', 'jsonUrl', 'link']));
    if (link == null || link.toString().isEmpty) return null;
    // Usually a file beside the list.
    final address = ModuleAddress.ofFile(list.resolveUri(link));
    final name = first(const ['name', 'sourceName', 'title']);
    return RepositoryEntry(
      address: address,
      name: name.isEmpty
          ? address.pathSegments.lastOrNull
                  ?.replaceFirst(RegExp(r'\.json$'), '') ??
              address.host
          : name,
      description: first(const ['description', 'language']),
    );
  }

  /// Where the file of the module is.
  final Uri address;
  final String name;
  final String description;

  /// See [ModuleDefinition.id].
  String get id => '$address';
}

/// Reads the addresses that people paste.
abstract final class ModuleAddress {
  /// Other apps hand out links that open themselves, with the address of the
  /// module in it, such as `sora://module?url=https://…`.
  static String within(String text) {
    final link = Uri.tryParse(text.trim());
    if (link == null ||
        !link.hasScheme ||
        const {'http', 'https'}.contains(link.scheme)) {
      return text;
    }
    try {
      return link.queryParameters['url'] ?? text;
    } on FormatException {
      return text;
    }
  }

  /// On GitHub people copy the address of the page that shows a file.
  static Uri ofFile(Uri address) {
    final parts = address.pathSegments;
    if (address.host != 'github.com' ||
        parts.length < 5 ||
        !const {'blob', 'raw'}.contains(parts[2])) {
      return address;
    }
    return Uri(
      scheme: 'https',
      host: 'raw.githubusercontent.com',
      pathSegments: [parts[0], parts[1], ...parts.skip(3)],
    );
  }
}

/// Whether [version] comes after [than], such as 1.10 after 1.9.
bool isNewerVersion(String version, String than) {
  List<int> parts(String text) => [
        for (final part in RegExp(r'\d+').allMatches(text))
          int.tryParse(part.group(0)!) ?? 0,
      ];
  final a = parts(version), b = parts(than);
  for (var i = 0; i < a.length || i < b.length; i++) {
    final difference =
        (i < a.length ? a[i] : 0) - (i < b.length ? b[i] : 0);
    if (difference != 0) return difference > 0;
  }
  return false;
}
