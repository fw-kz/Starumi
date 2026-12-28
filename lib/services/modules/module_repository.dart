// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:convert';
import 'dart:io';

import 'package:kazumi/services/logging/logger.dart';

import 'module_credentials.dart';
import 'module_models.dart';
import 'module_trust.dart';

/// What somebody has chosen for a show.
class SavedShowBinding {
  const SavedShowBinding({
    required this.showKey,
    required this.moduleId,
    required this.remoteShowId,
    this.show,
    this.season,
  });

  /// None of the modules has it.
  const SavedShowBinding.nowhere(this.showKey)
      : moduleId = '',
        remoteShowId = '',
        show = null,
        season = null;

  final String showKey;
  final String moduleId;
  final String remoteShowId;

  /// What the module said about it.
  final RemoteShowMatch? show;

  /// Which season of it, if there was any doubt.
  final int? season;

  bool get isNowhere => moduleId.isEmpty;

  Map<String, dynamic> toJson() => {
        'showKey': showKey,
        'moduleId': moduleId,
        'remoteShowId': remoteShowId,
        'show': ?show?.toJson(),
        'season': ?season,
      };

  factory SavedShowBinding.fromJson(Map<String, dynamic> json) {
    return SavedShowBinding(
      showKey: json['showKey'] as String? ?? '',
      moduleId: json['moduleId'] as String? ?? '',
      remoteShowId: json['remoteShowId'] as String? ?? '',
      show: RemoteShowMatch.fromJson(json['show']),
      season: json['season'] is int ? json['season'] as int : null,
    );
  }
}

/// A list of modules that somebody has added to the app.
class SavedRepository {
  const SavedRepository({
    required this.url,
    required this.name,
    this.author = '',
  });

  final String url;
  final String name;
  final String author;

  Map<String, dynamic> toJson() => {
        'url': url,
        'name': name,
        'author': author,
      };
}

class ModuleStateStore {
  ModuleStateStore({
    required Directory storageDir,
    ModuleCredentialsStore? credentials,
  })  : _stateFile = File('${storageDir.path}/starumi_modules_v1.json'),
        _credentials = credentials ?? ModuleCredentialsStore();

  final File _stateFile;
  final ModuleCredentialsStore _credentials;

  List<InstalledModuleState> _modules = [];
  Map<String, Map<String, String>> _nonSecretConfigs = {};
  Map<String, SavedShowBinding> _showBindings = {};
  List<SavedRepository> _repositories = [];

  List<InstalledModuleState> get modules => List.unmodifiable(_modules);
  List<SavedRepository> get repositories => List.unmodifiable(_repositories);

  /// Null when there is nothing yet.
  Future<String?> readText() async =>
      await _stateFile.exists() ? _stateFile.readAsString() : null;

  /// The new text takes the place of the old one at once, since half a file
  /// would take all modules away.
  Future<void> writeText(String text) async {
    await _stateFile.parent.create(recursive: true);
    final next = File('${_stateFile.path}.new');
    await next.writeAsString(text, flush: true);
    await next.rename(_stateFile.path);
  }

  /// Returns whether anything was ever kept. What can't be read any more is
  /// left out.
  Future<bool> load() async {
    final raw = await readText();
    if (raw == null || raw.trim().isEmpty) return false;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return true;
    List<Map<String, dynamic>> all(String key) => switch (decoded[key]) {
          final List list => list.whereType<Map<String, dynamic>>().toList(),
          _ => const [],
        };
    Map<String, dynamic> mapAt(String key) => switch (decoded[key]) {
          final Map<String, dynamic> map => map,
          _ => const {},
        };

    _modules = [];
    for (final json in all('modules')) {
      try {
        _modules.add(InstalledModuleState.fromJson(json));
      } catch (e) {
        KazumiLogger().w('ModuleStateStore: left out a module', error: e);
      }
    }

    _nonSecretConfigs = mapAt('nonSecretConfigs').map(
      (k, v) => MapEntry(
        k,
        v is Map<String, dynamic>
            ? v.map((fk, fv) => MapEntry(fk, fv?.toString() ?? ''))
            : <String, String>{},
      ),
    );

    _showBindings = {
      for (final MapEntry(:key, :value) in mapAt('showBindings').entries)
        if (value is Map<String, dynamic>) key: SavedShowBinding.fromJson(value),
    };

    _repositories = [
      for (final json in all('repositories'))
        if (json case {'url': final String url, 'name': final String name})
          SavedRepository(url: url, name: name, author: '${json['author'] ?? ''}'),
    ];
    return true;
  }

  Future<void>? _saving;

  /// One after the other, in the order in which things have changed.
  Future<void> save() {
    final text = jsonEncode({
      'modules': _modules.map((m) => m.toJson()).toList(),
      'nonSecretConfigs': _nonSecretConfigs,
      'showBindings': _showBindings.map((k, v) => MapEntry(k, v.toJson())),
      'repositories': _repositories.map((r) => r.toJson()).toList(),
    });
    return _saving = _writeAfter(_saving, text);
  }

  Future<void> _writeAfter(Future<void>? before, String text) async {
    try {
      await before;
    } catch (_) {
      // Whoever has made that change was told.
    }
    await writeText(text);
  }

  Future<void> addOrUpdateModule(StarumiModule module) async {
    final idx = _modules.indexWhere((m) => m.module.id == module.id);
    if (idx >= 0) {
      _modules[idx] = _modules[idx].copyWith(module: module);
    } else {
      _modules.add(InstalledModuleState(module: module, enabled: true));
    }
    await save();
  }

  Future<void> setEnabled(String moduleId, bool enabled) async {
    final idx = _modules.indexWhere((m) => m.module.id == moduleId);
    if (idx < 0) return;
    _modules[idx] = _modules[idx].copyWith(enabled: enabled);
    await save();
  }

  Future<void> setPinned(String moduleId, bool pinned) async {
    final idx = _modules.indexWhere((m) => m.module.id == moduleId);
    if (idx < 0) return;
    _modules[idx] = _modules[idx].copyWith(pinned: pinned);
    await save();
  }

  Future<void> reorder(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _modules.length) return;
    var target = newIndex;
    if (oldIndex < target) target -= 1;
    if (target < 0 || target >= _modules.length) return;
    final item = _modules.removeAt(oldIndex);
    _modules.insert(target, item);
    await save();
  }

  Future<void> removeModule(String moduleId) async {
    _modules.removeWhere((m) => m.module.id == moduleId);
    _nonSecretConfigs.remove(moduleId);
    _showBindings.removeWhere((_, b) => b.moduleId == moduleId);
    await _credentials.deleteAllForModule(moduleId);
    await save();
  }

  /// Whether anything was entered for a module, even if all of it is secret.
  bool hasConfigFor(String moduleId) => _nonSecretConfigs.containsKey(moduleId);

  Map<String, String> nonSecretConfigFor(String moduleId) {
    return Map<String, String>.from(_nonSecretConfigs[moduleId] ?? const {});
  }

  /// With the [trust] that somebody has given the server on the way.
  Future<void> saveAuthValues({
    required StarumiModule module,
    required Map<String, String> values,
    ModuleTrust? trust,
  }) async {
    final nonSecret = <String, String>{...?trust?.entry};
    for (final field in module.askedFields) {
      final rawVal = values[field.key] ?? '';
      if (field.secret) {
        if (rawVal.isNotEmpty) {
          await _credentials.writeSecret(
            moduleId: module.id,
            fieldKey: field.key,
            value: rawVal,
          );
        }
      } else {
        nonSecret[field.key] = rawVal;
      }
    }
    _nonSecretConfigs[module.id] = nonSecret;
    await save();
  }

  Future<void> forgetAuthValues(String moduleId) async {
    _nonSecretConfigs.remove(moduleId);
    await _credentials.deleteAllForModule(moduleId);
    await save();
  }

  SavedShowBinding? bindingForShow(String showKey) => _showBindings[showKey];

  Future<void> saveShowBinding(SavedShowBinding binding) async {
    _showBindings[binding.showKey] = binding;
    await save();
  }

  Future<void> addRepository(SavedRepository repository) async {
    _repositories
      ..removeWhere((other) => other.url == repository.url)
      ..add(repository);
    await save();
  }

  Future<void> removeRepository(String url) async {
    _repositories.removeWhere((other) => other.url == url);
    await save();
  }
}
