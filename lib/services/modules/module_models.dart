// SPDX-License-Identifier: GPL-3.0-or-later

import 'module_trust.dart';

/// Text that somebody wrote by hand, where a version may well be a number.
String _text(Object? value) =>
    value is String || value is num ? '$value'.trim() : '';

/// Copied out of a chat, an address often comes as "[address](address)".
String _address(Object? value) {
  final text = _text(value);
  return RegExp(r'^\[.*\]\((.*)\)$').firstMatch(text)?.group(1) ?? text;
}

class ModuleSourceSpec {
  const ModuleSourceSpec({
    this.defaultBaseUrl = '',
    this.allowCustomBaseUrl = true,
    this.timeoutSeconds = 12,
  });

  final String defaultBaseUrl;
  final bool allowCustomBaseUrl;
  final int timeoutSeconds;

  Duration get timeout => Duration(seconds: timeoutSeconds.clamp(2, 60));

  factory ModuleSourceSpec.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ModuleSourceSpec();
    final rawTimeout = json['timeoutSeconds'];
    final parsedTimeout = rawTimeout is int
        ? rawTimeout
        : int.tryParse(rawTimeout?.toString() ?? '') ?? 12;

    return ModuleSourceSpec(
      defaultBaseUrl: _address(json['defaultBaseUrl']),
      allowCustomBaseUrl: json['allowCustomBaseUrl'] != false,
      timeoutSeconds: parsedTimeout,
    );
  }

  Map<String, dynamic> toJson() => {
        'defaultBaseUrl': defaultBaseUrl,
        'allowCustomBaseUrl': allowCustomBaseUrl,
        'timeoutSeconds': timeoutSeconds,
      };
}

class ModuleAuthField {
  const ModuleAuthField({
    required this.key,
    required this.label,
    this.secret = false,
    this.required = false,
    this.help = '',
  });

  /// What the address of the server is called.
  static const baseUrl = 'baseUrl';

  final String key;
  final String label;
  final bool secret;
  final bool required;

  /// Where people find it, if the module says that.
  final String help;

  factory ModuleAuthField.fromJson(Map<String, dynamic> json) {
    final key = _text(json['key']);
    final label = _text(json['label']);
    return ModuleAuthField(
      key: key,
      label: label.isEmpty ? key : label,
      secret: json['secret'] == true,
      required: json['required'] == true,
      help: _text(json['help']),
    );
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'label': label,
        'secret': secret,
        'required': required,
        if (help.isNotEmpty) 'help': help,
      };
}

class ModuleAuthInject {
  const ModuleAuthInject({
    required this.location,
    required this.name,
    required this.fieldKey,
    this.prefix = '',
  });

  /// 'header' or 'query'
  final String location;
  final String name;
  final String fieldKey;
  final String prefix;

  factory ModuleAuthInject.fromJson(Map<String, dynamic> json) {
    return ModuleAuthInject(
      location: _text(json['location'] ?? 'header'),
      name: _text(json['name']),
      fieldKey: _text(json['fieldKey']),
      prefix: json['prefix'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'location': location,
        'name': name,
        'fieldKey': fieldKey,
        'prefix': prefix,
      };
}

class ModuleAuthSpec {
  const ModuleAuthSpec({
    this.type = 'none',
    this.fields = const [],
    this.inject,
  });

  final String type;
  final List<ModuleAuthField> fields;
  final ModuleAuthInject? inject;

  factory ModuleAuthSpec.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ModuleAuthSpec();
    final rawFields = json['fields'] as List<dynamic>? ?? const [];
    final rawInject = json['inject'];
    return ModuleAuthSpec(
      type: _text(json['type'] ?? 'none'),
      fields: rawFields
          .whereType<Map<String, dynamic>>()
          .map(ModuleAuthField.fromJson)
          .where((f) => f.key.isNotEmpty && !ModuleTrust.reserves(f.key))
          .toList(),
      inject: rawInject is Map<String, dynamic>
          ? ModuleAuthInject.fromJson(rawInject)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'type': type,
        'fields': fields.map((f) => f.toJson()).toList(),
        if (inject != null) 'inject': inject!.toJson(),
      };
}

class ModuleRequestSpec {
  const ModuleRequestSpec({
    this.method = 'GET',
    required this.path,
    this.query = const {},
    this.headers = const {},
    this.mapping = const {},
  });

  final String method;
  final String path;
  final Map<String, String> query;
  final Map<String, String> headers;
  final Map<String, dynamic> mapping;

  factory ModuleRequestSpec.fromJson(Map<String, dynamic> json) {
    final rawQuery = json['query'] as Map<String, dynamic>? ?? const {};
    final rawHeaders = json['headers'] as Map<String, dynamic>? ?? const {};
    return ModuleRequestSpec(
      method: _text(json['method'] ?? 'GET').toUpperCase(),
      path: _text(json['path']),
      query: rawQuery.map((k, v) => MapEntry(k, v?.toString() ?? '')),
      headers: rawHeaders.map((k, v) => MapEntry(k, v?.toString() ?? '')),
      mapping: json['mapping'] as Map<String, dynamic>? ?? const {},
    );
  }

  Map<String, dynamic> toJson() => {
        'method': method,
        'path': path,
        'query': query,
        'headers': headers,
        'mapping': mapping,
      };
}

class ModuleRequests {
  const ModuleRequests({
    required this.search,
    required this.episodes,
    required this.stream,
  });

  final ModuleRequestSpec search;
  final ModuleRequestSpec episodes;
  final ModuleRequestSpec stream;

  factory ModuleRequests.fromJson(Map<String, dynamic> json) {
    final searchJson = json['search'] as Map<String, dynamic>?;
    final episodesJson = json['episodes'] as Map<String, dynamic>?;
    final streamJson = json['stream'] as Map<String, dynamic>?;
    if (searchJson == null || episodesJson == null || streamJson == null) {
      throw ArgumentError('Missing required request definitions');
    }
    return ModuleRequests(
      search: ModuleRequestSpec.fromJson(searchJson),
      episodes: ModuleRequestSpec.fromJson(episodesJson),
      stream: ModuleRequestSpec.fromJson(streamJson),
    );
  }

  Map<String, dynamic> toJson() => {
        'search': search.toJson(),
        'episodes': episodes.toJson(),
        'stream': stream.toJson(),
      };
}

class StarumiModule {
  const StarumiModule({
    required this.formatVersion,
    required this.id,
    required this.name,
    required this.version,
    required this.author,
    this.icon = '',
    this.source = const ModuleSourceSpec(),
    this.auth = const ModuleAuthSpec(),
    required this.requests,
    this.sourceUrl,
  });

  final int formatVersion;
  final String id;
  final String name;
  final String version;
  final String author;
  final String icon;
  final ModuleSourceSpec source;
  final ModuleAuthSpec auth;
  final ModuleRequests requests;
  final String? sourceUrl;

  /// What to ask for before the first request. The address of the server is
  /// part of it when the module doesn't know one, and never when it is fixed.
  List<ModuleAuthField> get askedFields {
    const address = ModuleAuthField.baseUrl;
    final isKnown = source.defaultBaseUrl.isNotEmpty;
    return [
      if (!isKnown && !auth.fields.any((field) => field.key == address))
        const ModuleAuthField(
          key: address,
          label: 'Server address',
          required: true,
        ),
      for (final field in auth.fields)
        if (field.key != address)
          field
        else if (!isKnown || source.allowCustomBaseUrl)
          ModuleAuthField(
            key: address,
            label: field.label,
            required: !isKnown || field.required,
            help: field.help,
          ),
    ];
  }

  factory StarumiModule.fromJson(
    Map<String, dynamic> json, {
    String? sourceUrl,
  }) {
    final versionRaw = json['formatVersion'];
    final formatVersion = versionRaw is int
        ? versionRaw
        : int.tryParse(versionRaw?.toString() ?? '') ?? 0;
    final id = _text(json['id']);
    final name = _text(json['name']);
    final version = _text(json['version']);
    final author = _text(json['author']);
    final reqJson = json['requests'] as Map<String, dynamic>?;

    if (id.isEmpty || name.isEmpty || reqJson == null) {
      throw ArgumentError('Missing required module metadata');
    }

    return StarumiModule(
      formatVersion: formatVersion,
      id: id,
      name: name,
      version: version.isEmpty ? '1.0.0' : version,
      author: author.isEmpty ? 'Unknown' : author,
      icon: _address(json['icon']),
      source: ModuleSourceSpec.fromJson(json['source'] as Map<String, dynamic>?),
      auth: ModuleAuthSpec.fromJson(json['auth'] as Map<String, dynamic>?),
      requests: ModuleRequests.fromJson(reqJson),
      sourceUrl: sourceUrl ?? json['sourceUrl'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'formatVersion': formatVersion,
        'id': id,
        'name': name,
        'version': version,
        'author': author,
        'icon': icon,
        'source': source.toJson(),
        'auth': auth.toJson(),
        'requests': requests.toJson(),
        if (sourceUrl != null) 'sourceUrl': sourceUrl,
      };

  StarumiModule copyWith({
    int? formatVersion,
    String? id,
    String? name,
    String? version,
    String? author,
    String? icon,
    ModuleSourceSpec? source,
    ModuleAuthSpec? auth,
    ModuleRequests? requests,
    String? sourceUrl,
  }) {
    return StarumiModule(
      formatVersion: formatVersion ?? this.formatVersion,
      id: id ?? this.id,
      name: name ?? this.name,
      version: version ?? this.version,
      author: author ?? this.author,
      icon: icon ?? this.icon,
      source: source ?? this.source,
      auth: auth ?? this.auth,
      requests: requests ?? this.requests,
      sourceUrl: sourceUrl ?? this.sourceUrl,
    );
  }
}

class InstalledModuleState {
  const InstalledModuleState({
    required this.module,
    this.enabled = true,
    this.pinned = false,
  });

  final StarumiModule module;
  final bool enabled;
  final bool pinned;

  InstalledModuleState copyWith({
    StarumiModule? module,
    bool? enabled,
    bool? pinned,
  }) {
    return InstalledModuleState(
      module: module ?? this.module,
      enabled: enabled ?? this.enabled,
      pinned: pinned ?? this.pinned,
    );
  }

  Map<String, dynamic> toJson() => {
        'module': module.toJson(),
        'enabled': enabled,
        'pinned': pinned,
      };

  factory InstalledModuleState.fromJson(Map<String, dynamic> json) {
    return InstalledModuleState(
      module: StarumiModule.fromJson(json['module'] as Map<String, dynamic>),
      enabled: json['enabled'] != false,
      pinned: json['pinned'] == true,
    );
  }
}

class ModuleRepoEntry {
  const ModuleRepoEntry({
    required this.id,
    required this.name,
    required this.url,
    this.version = '',
    this.author = '',
  });

  final String id;
  final String name;
  final String url;
  final String version;
  final String author;

  /// The file of a module is often beside the [list], and its address only says
  /// how to get there.
  factory ModuleRepoEntry.fromJson(Map<String, dynamic> json, {Uri? list}) {
    final url = _address(json['url']);
    final uri = Uri.tryParse(url);
    return ModuleRepoEntry(
      id: _text(json['id']),
      name: _text(json['name']),
      url: url.isEmpty || list == null || uri == null
          ? url
          : '${list.resolveUri(uri)}',
      version: _text(json['version']),
      author: _text(json['author']),
    );
  }
}

class ModuleRepositoryManifest {
  const ModuleRepositoryManifest({
    required this.name,
    required this.author,
    required this.modules,
    this.url,
  });

  final String name;
  final String author;
  final List<ModuleRepoEntry> modules;

  /// Where the list is. Null for one from a file.
  final String? url;

  static bool isOne(Map<String, dynamic> json) =>
      json['modules'] is List && json['requests'] == null;

  factory ModuleRepositoryManifest.fromJson(
    Map<String, dynamic> json, {
    String? url,
  }) {
    final rawList = json['modules'] as List<dynamic>? ?? const [];
    final list = url == null ? null : Uri.parse(url);
    return ModuleRepositoryManifest(
      name: _text(json['name'] ?? 'Repository'),
      author: _text(json['author'] ?? 'Unknown'),
      modules: rawList
          .whereType<Map<String, dynamic>>()
          .map((entry) => ModuleRepoEntry.fromJson(entry, list: list))
          .where((e) => e.url.isNotEmpty && e.name.isNotEmpty)
          .toList(),
      url: url,
    );
  }
}

class RemoteShowMatch {
  const RemoteShowMatch({
    required this.moduleId,
    required this.moduleName,
    required this.showId,
    required this.title,
    this.originalTitle = '',
    this.year,
  });

  /// Null for what was stored in a way that can't be read any more.
  static RemoteShowMatch? fromJson(Object? json) => switch (json) {
        {
          'moduleId': final String moduleId,
          'moduleName': final String moduleName,
          'showId': final String showId,
          'title': final String title,
        } =>
          RemoteShowMatch(
            moduleId: moduleId,
            moduleName: moduleName,
            showId: showId,
            title: title,
            originalTitle: '${json['originalTitle'] ?? ''}',
            year: json['year'] is int ? json['year'] as int : null,
          ),
        _ => null,
      };

  final String moduleId;
  final String moduleName;
  final String showId;
  final String title;
  final String originalTitle;
  final int? year;

  Map<String, dynamic> toJson() => {
        'moduleId': moduleId,
        'moduleName': moduleName,
        'showId': showId,
        'title': title,
        if (originalTitle.isNotEmpty) 'originalTitle': originalTitle,
        'year': ?year,
      };
}

class RemoteEpisodeItem {
  const RemoteEpisodeItem({
    required this.episodeId,
    required this.title,
    this.season,
    this.episodeNumber,
    this.aired,
  });

  /// Null for what was stored in a way that can't be read any more.
  static RemoteEpisodeItem? fromJson(Object? json) => switch (json) {
        {'episodeId': final String episodeId, 'title': final String title} =>
          RemoteEpisodeItem(
            episodeId: episodeId,
            title: title,
            season: json['season'] is int ? json['season'] as int : null,
            episodeNumber: json['episode'] is int ? json['episode'] as int : null,
            aired: DateTime.tryParse('${json['aired'] ?? ''}'),
          ),
        _ => null,
      };

  final String episodeId;
  final String title;

  /// Null when the library has no seasons. The specials are season 0.
  final int? season;

  /// As the library counts, which may start over with each season or not.
  final int? episodeNumber;
  final DateTime? aired;

  Map<String, dynamic> toJson() => {
        'episodeId': episodeId,
        'title': title,
        'season': ?season,
        'episode': ?episodeNumber,
        'aired': ?aired?.toIso8601String(),
      };
}

class ModuleSubtitleTrack {
  const ModuleSubtitleTrack({
    required this.url,
    this.language,
    this.label,
  });

  final String url;
  final String? language;
  final String? label;
}

class ResolvedModuleStream {
  const ResolvedModuleStream({
    required this.moduleId,
    required this.moduleName,
    required this.streamUrl,
    this.headers = const {},
    this.subtitles = const [],
  });

  final String moduleId;
  final String moduleName;
  final String streamUrl;
  final Map<String, String> headers;
  final List<ModuleSubtitleTrack> subtitles;
}
