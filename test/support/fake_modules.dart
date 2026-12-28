import 'dart:convert';
import 'dart:io';

import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/services/modules/module_credentials.dart';
import 'package:kazumi/services/modules/module_models.dart';
import 'package:kazumi/services/modules/module_repository.dart';
import 'package:kazumi/services/modules/repo_loader.dart';

/// One of the examples in the guide.
Map<String, dynamic> exampleFile(String name) =>
    jsonDecode(File('docs/modules/$name.json').readAsStringSync())
        as Map<String, dynamic>;

StarumiModule exampleModule(
  String name, {
  Map<String, dynamic> changes = const {},
  String? sourceUrl,
}) =>
    RepoLoader().parseModuleJson({...exampleFile(name), ...changes},
        sourceUrl: sourceUrl);

/// Takes the place of the Keychain.
class FakeCredentials extends ModuleCredentialsStore {
  /// By the module, and then by the field.
  final secrets = <String, Map<String, String>>{};

  /// Whether the Keychain refuses everything.
  bool isBroken = false;
  final _notKept = <String, Map<String, String>>{};

  @override
  bool keepsSecretsOf(String moduleId) => !_notKept.containsKey(moduleId);

  @override
  Future<void> writeSecret({
    required String moduleId,
    required String fieldKey,
    required String value,
  }) async =>
      ((isBroken ? _notKept : secrets)[moduleId] ??= {})[fieldKey] = value;

  @override
  Future<String?> readSecret({
    required String moduleId,
    required String fieldKey,
  }) async =>
      (_notKept[moduleId] ?? secrets[moduleId])?[fieldKey];

  @override
  Future<void> deleteAllForModule(String moduleId) async {
    secrets.remove(moduleId);
    _notKept.remove(moduleId);
  }

  @override
  Future<void> deleteAll() async => secrets.clear();
}

/// What is on the disk of the phone. A file never finishes in a test in which
/// time stands still.
class FakeDisk {
  String? text;

  Future<ModuleStateStore> open(ModuleCredentialsStore credentials) async =>
      _Store(this, credentials);
}

class _Store extends ModuleStateStore {
  _Store(this._disk, ModuleCredentialsStore credentials)
      : super(storageDir: Directory('/nowhere'), credentials: credentials);

  final FakeDisk _disk;

  @override
  Future<String?> readText() async => _disk.text;

  @override
  Future<void> writeText(String text) async => _disk.text = text;
}

/// What the modules had of shows, for as long as a test runs.
class FakeListings implements ListingStore {
  final _texts = <int, String>{};

  @override
  List<int> get shows => _texts.keys.toList();

  @override
  bool hasOlderModules = false;

  @override
  String? read(int showId) => _texts[showId];

  @override
  Future<void> write(int showId, String? text) async =>
      text == null ? _texts.remove(showId) : _texts[showId] = text;
}
