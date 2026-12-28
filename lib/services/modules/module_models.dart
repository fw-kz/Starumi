// SPDX-License-Identifier: GPL-3.0-or-later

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
      defaultBaseUrl: (json['defaultBaseUrl'] as String? ?? '').trim(),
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
  });

  final String key;
  final String label;
  final bool secret;
  final bool required;

  factory ModuleAuthField.fromJson(Map<String, dynamic> json) {
    return ModuleAuthField(
      key: (json['key'] as String? ?? '').trim(),
      label: (json['label'] as String? ?? '').trim(),
      secret: json['secret'] == true,
      required: json['required'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'label': label,
        'secret': secret,
        'required': required,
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
      location: (json['location'] as String? ?? 'header').trim(),
      name: (json['name'] as String? ?? '').trim(),
      fieldKey: (json['fieldKey'] as String? ?? '').trim(),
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
      type: (json['type'] as String? ?? 'none').trim(),
      fields: rawFields
          .whereType<Map<String, dynamic>>()
          .map(ModuleAuthField.fromJson)
          .where((f) => f.key.isNotEmpty)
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
      method: ((json['method'] as String?) ?? 'GET').toUpperCase().trim(),
      path: (json['path'] as String? ?? '').trim(),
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

  factory StarumiModule.fromJson(
    Map<String, dynamic> json, {
    String? sourceUrl,
  }) {
    final versionRaw = json['formatVersion'];
    final formatVersion = versionRaw is int
        ? versionRaw
        : int.tryParse(versionRaw?.toString() ?? '') ?? 0;
    final id = (json['id'] as String? ?? '').trim();
    final name = (json['name'] as String? ?? '').trim();
    final version = (json['version'] as String? ?? '').trim();
    final author = (json['author'] as String? ?? '').trim();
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
      icon: (json['icon'] as String? ?? '').trim(),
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

  factory ModuleRepoEntry.fromJson(Map<String, dynamic> json) {
    return ModuleRepoEntry(
      id: (json['id'] as String? ?? '').trim(),
      name: (json['name'] as String? ?? '').trim(),
      url: (json['url'] as String? ?? '').trim(),
      version: (json['version'] as String? ?? '').trim(),
      author: (json['author'] as String? ?? '').trim(),
    );
  }
}

class ModuleRepositoryManifest {
  const ModuleRepositoryManifest({
    required this.name,
    required this.author,
    required this.modules,
  });

  final String name;
  final String author;
  final List<ModuleRepoEntry> modules;

  factory ModuleRepositoryManifest.fromJson(Map<String, dynamic> json) {
    final rawList = json['modules'] as List<dynamic>? ?? const [];
    return ModuleRepositoryManifest(
      name: (json['name'] as String? ?? 'Repository').trim(),
      author: (json['author'] as String? ?? 'Unknown').trim(),
      modules: rawList
          .whereType<Map<String, dynamic>>()
          .map(ModuleRepoEntry.fromJson)
          .where((e) => e.url.isNotEmpty && e.name.isNotEmpty)
          .toList(),
    );
  }
}

class RemoteShowMatch {
  const RemoteShowMatch({
    required this.moduleId,
    required this.moduleName,
    required this.showId,
    required this.title,
    this.year,
  });

  final String moduleId;
  final String moduleName;
  final String showId;
  final String title;
  final int? year;
}

class RemoteEpisodeItem {
  const RemoteEpisodeItem({
    required this.episodeId,
    required this.title,
    this.season,
    this.episodeNumber,
  });

  final String episodeId;
  final String title;
  final int? season;
  final int? episodeNumber;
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
