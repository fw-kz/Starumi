// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:convert';
import 'dart:io';

import 'module_credentials.dart';
import 'module_models.dart';

class SavedShowBinding {
  const SavedShowBinding({
    required this.showKey,
    required this.moduleId,
    required this.remoteShowId,
  });

  final String showKey;
  final String moduleId;
  final String remoteShowId;

  Map<String, dynamic> toJson() => {
        'showKey': showKey,
        'moduleId': moduleId,
        'remoteShowId': remoteShowId,
      };

  factory SavedShowBinding.fromJson(Map<String, dynamic> json) {
    return SavedShowBinding(
      showKey: json['showKey'] as String? ?? '',
      moduleId: json['moduleId'] as String? ?? '',
      remoteShowId: json['remoteShowId'] as String? ?? '',
    );
  }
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

  List<InstalledModuleState> get modules => List.unmodifiable(_modules);

  Future<void> load() async {
    if (!await _stateFile.exists()) return;
    final raw = await _stateFile.readAsString();
    if (raw.trim().isEmpty) return;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return;

    final rawMods = decoded['modules'] as List<dynamic>? ?? const [];
    _modules = rawMods
        .whereType<Map<String, dynamic>>()
        .map(InstalledModuleState.fromJson)
        .toList();

    final rawConfigs =
        decoded['nonSecretConfigs'] as Map<String, dynamic>? ?? const {};
    _nonSecretConfigs = rawConfigs.map(
      (k, v) => MapEntry(
        k,
        v is Map<String, dynamic>
            ? v.map((fk, fv) => MapEntry(fk, fv?.toString() ?? ''))
            : <String, String>{},
      ),
    );

    final rawBindings =
        decoded['showBindings'] as Map<String, dynamic>? ?? const {};
    _showBindings = rawBindings.map((k, v) {
      final binding = SavedShowBinding.fromJson(
        v is Map<String, dynamic> ? v : const {},
      );
      return MapEntry(k, binding);
    });
  }

  Future<void> save() async {
    await _stateFile.parent.create(recursive: true);
    final payload = {
      'modules': _modules.map((m) => m.toJson()).toList(),
      'nonSecretConfigs': _nonSecretConfigs,
      'showBindings': _showBindings.map((k, v) => MapEntry(k, v.toJson())),
    };
    await _stateFile.writeAsString(jsonEncode(payload));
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

  Map<String, String> nonSecretConfigFor(String moduleId) {
    return Map<String, String>.from(_nonSecretConfigs[moduleId] ?? const {});
  }

  Future<void> saveAuthValues({
    required StarumiModule module,
    required Map<String, String> values,
  }) async {
    final nonSecret = <String, String>{};
    for (final field in module.auth.fields) {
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

  SavedShowBinding? bindingForShow(String showKey) => _showBindings[showKey];

  Future<void> saveShowBinding(SavedShowBinding binding) async {
    _showBindings[binding.showKey] = binding;
    await save();
  }
}
