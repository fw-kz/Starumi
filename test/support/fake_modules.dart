import 'dart:convert';
import 'dart:io';

import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/services/modules/module_accounts.dart';

/// One of the examples in the guide.
Map<String, dynamic> exampleModule(String name) =>
    jsonDecode(File('docs/modules/$name.json').readAsStringSync())
        as Map<String, dynamic>;

/// Keeps the list of modules for as long as a test runs.
class FakeStore implements ModuleStore {
  String? text;

  @override
  String? read() => text;

  @override
  Future<void> write(String state) async => text = state;

  final _shows = <int, String>{};

  @override
  List<int> get shows => _shows.keys.toList();

  @override
  String? readShow(int showId) => _shows[showId];

  @override
  Future<void> writeShow(int showId, String? text) async =>
      text == null ? _shows.remove(showId) : _shows[showId] = text;
}

/// Takes the place of the Keychain.
class FakeAccounts implements ModuleAccounts {
  final values = <String, Map<String, String>>{};

  /// Whether the Keychain refuses everything.
  bool isBroken = false;

  @override
  Future<Map<String, String>?> read(String moduleId) async => values[moduleId];

  @override
  Future<bool> write(String moduleId, Map<String, String> account) async {
    if (!isBroken) values[moduleId] = account;
    return !isBroken;
  }

  @override
  Future<void> delete(String moduleId) async => values.remove(moduleId);

  @override
  Future<void> deleteAll() async => values.clear();
}
